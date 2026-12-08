//
//  PMAppDelegate.m
//  ProxyMenu
//
//  Created by Xu Jiwei on 13-9-4.
//  Copyright (c) 2013年 TickPlant. All rights reserved.
//

#import "PMAppDelegate.h"

#import "ProxyInfo.h"

#define kProxyPAC       @"PAC"
#define kProxySOCKS     @"SOCKS"
#define kProxyHTTP      @"HTTP"

static AuthorizationRef authRef;
static AuthorizationFlags authFlags;


@interface PMAppDelegate ()
@property (nonatomic, strong)   ProxyInfo       *selectedProxy;
@end


@implementation PMAppDelegate {
    IBOutlet    NSMenu                  *statusItemMenu;
    IBOutlet    NSArrayController       *proxiesArrayController;
    
    NSStatusItem                        *statusItem;
    
    NSMutableDictionary                 *previousDeviceProxies;
}

@synthesize persistentStoreCoordinator = _persistentStoreCoordinator;
@synthesize managedObjectModel = _managedObjectModel;
@synthesize managedObjectContext = _managedObjectContext;

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
    statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:28.0];
    NSImage *icon = [NSImage imageNamed:@"status_item_icon"];
    [icon setTemplate:YES];
    statusItem.image = icon;
	statusItem.button.alphaValue = 0.45; // Тусклая иконка при запуске (прокси выкл)
    statusItem.menu = statusItemMenu;
    [statusItem setHighlightMode:YES];
    
    previousDeviceProxies = [NSMutableDictionary new];
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    if ([proxiesArrayController.content count] == 0) {
        [self showMainWindow:nil];
    }
}

#pragma mark - Menu delegate

- (void)menuNeedsUpdate:(NSMenu *)menu {
    while (![menu.itemArray[2] isSeparatorItem]) {
        [menu removeItemAtIndex:2];
    }
    
    BOOL hasProxies = NO;
    
    for (ProxyInfo *proxy in [proxiesArrayController.content reverseObjectEnumerator]) {
        if (proxy.name.length > 0 && proxy.address.length > 0) {
            NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:proxy.name action:@selector(setProxyWithMenuItem:) keyEquivalent:@""];
            menuItem.target = self;
            menuItem.representedObject = proxy;
            
            if (self.selectedProxy == proxy) {
                [menuItem setState:NSOnState];
            }
            
            [menu insertItem:menuItem atIndex:2];
            hasProxies = YES;
        }
    }
    
    if (!hasProxies) {
        NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:@"No Proxies" action:NULL keyEquivalent:@""];
        [menuItem setEnabled:NO];
        [menu insertItem:menuItem atIndex:2];
    }
    
    [menu.itemArray[0] setState:(self.selectedProxy != nil ? NSOffState : NSOnState)];
}

#pragma mark - Actions

- (IBAction)quitApp:(id)sender {
    if ([self applicationShouldTerminate:NSApp] == NSTerminateNow) {
        [NSApp terminate:nil];
    }
}


- (IBAction)setProxyWithMenuItem:(id)sender {
    self.selectedProxy = [sender representedObject];
}


- (IBAction)useDirectConnection:(id)sender {
    self.selectedProxy = nil;
}


- (IBAction)useSelectedProxy:(id)sender {
    if (proxiesArrayController.selectedObjects.count > 0) {
        self.selectedProxy = proxiesArrayController.selectedObjects.lastObject;
    }
}


- (IBAction)showMainWindow:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [self.window orderFront:nil];
}


- (IBAction)refreshCurrentProxy:(id)sender {
    ProxyInfo *proxy = self.selectedProxy;
    self.selectedProxy = nil;
    [NSThread sleepForTimeInterval:0.1];
    self.selectedProxy = proxy;
}


#pragma mark - NSWindow delegate

- (BOOL)windowShouldClose:(id)sender {
    [self.window orderOut:nil];
    return NO;
}


#pragma mark - Properties

- (NSArray *)proxyTypes {
    return @[@"SOCKS", @"HTTP", @"PAC"];
}


- (void)setSelectedProxy:(ProxyInfo *)selectedProxy {
    if (_selectedProxy != selectedProxy) {
        _selectedProxy = selectedProxy;
        
        [self toggleSystemProxy:(selectedProxy != nil)];
    }
}

#pragma mark - Modify System Proxy  !!! Modifiet this Block - kkpnvll !!!  

- (void)runNetworkSetupWithArgs:(NSArray<NSString *> *)args {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/sbin/networksetup";
    task.arguments = args;
    [task launch];
    [task waitUntilExit];
}

- (NSArray<NSString *> *)activeNetworkServices {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/sbin/networksetup";
    task.arguments = @[@"-listallnetworkservices"];
    
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    [task launch];
    [task waitUntilExit];
    
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    
    NSMutableArray<NSString *> *services = [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0 &&
            ![trimmed hasPrefix:@"An asterisk"] &&
            ![trimmed hasPrefix:@"*"] &&
            ![trimmed containsString:@"Bluetooth"] &&
            ![trimmed containsString:@"Thunderbolt"]) {
            [services addObject:trimmed];
        }
    }
    return services;
}

- (void)toggleSystemProxy:(BOOL)useProxy {
    // 1. Мгновенно обновляем яркость иконки в интерфейсе (без задержек)
    BOOL isActive = (useProxy && self.selectedProxy != nil);
    statusItem.button.alphaValue = isActive ? 1.0 : 0.45;

    // 2. Копируем параметры прокси перед отправкой в фоновый поток
    NSString *proxyPort = isActive ? [NSString stringWithFormat:@"%d", [self.selectedProxy.port intValue]] : nil;
    NSString *proxyAddress = isActive ? [self.selectedProxy.address copy] : nil;
    NSString *proxyType = isActive ? [self.selectedProxy.type copy] : nil;

    // 3. Применяем настройки сети в фоне, чтобы интерфейс не зависал
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSArray<NSString *> *services = [self activeNetworkServices];
        
        for (NSString *service in services) {
            [self runNetworkSetupWithArgs:@[@"-setwebproxystate", service, @"off"]];
            [self runNetworkSetupWithArgs:@[@"-setsecurewebproxystate", service, @"off"]];
            [self runNetworkSetupWithArgs:@[@"-setsocksfirewallproxystate", service, @"off"]];
            [self runNetworkSetupWithArgs:@[@"-setautoproxystate", service, @"off"]];
            
            if (isActive && proxyAddress.length > 0) {
                if (proxyType == nil || [proxyType isEqualToString:kProxyPAC]) {
                    [self runNetworkSetupWithArgs:@[@"-setautoproxyurl", service, proxyAddress]];
                } else if ([proxyType isEqualToString:kProxyHTTP]) {
                    [self runNetworkSetupWithArgs:@[@"-setwebproxy", service, proxyAddress, proxyPort]];
                    [self runNetworkSetupWithArgs:@[@"-setsecurewebproxy", service, proxyAddress, proxyPort]];
                } else if ([proxyType isEqualToString:kProxySOCKS]) {
                    [self runNetworkSetupWithArgs:@[@"-setsocksfirewallproxy", service, proxyAddress, proxyPort]];
                }
            }
        }
    });
}

#pragma mark - Core Data

// Returns the directory the application uses to store the Core Data store file. This code uses a directory named "com.xujiwei.ProxyMenu" in the user's Application Support directory.
- (NSURL *)applicationFilesDirectory
{
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSURL *appSupportURL = [[fileManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] lastObject];
    return [appSupportURL URLByAppendingPathComponent:@"ProxyMenu"];
}

// Creates if necessary and returns the managed object model for the application.
- (NSManagedObjectModel *)managedObjectModel
{
    if (_managedObjectModel) {
        return _managedObjectModel;
    }
	
    NSURL *modelURL = [[NSBundle mainBundle] URLForResource:@"ProxyMenu" withExtension:@"momd"];
    _managedObjectModel = [[NSManagedObjectModel alloc] initWithContentsOfURL:modelURL];
    return _managedObjectModel;
}

// Returns the persistent store coordinator for the application. This implementation creates and return a coordinator, having added the store for the application to it. (The directory for the store is created, if necessary.)
- (NSPersistentStoreCoordinator *)persistentStoreCoordinator
{
    if (_persistentStoreCoordinator) {
        return _persistentStoreCoordinator;
    }
    
    NSManagedObjectModel *mom = [self managedObjectModel];
    if (!mom) {
        NSLog(@"%@:%@ No model to generate a store from", [self class], NSStringFromSelector(_cmd));
        return nil;
    }
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSURL *applicationFilesDirectory = [self applicationFilesDirectory];
    NSError *error = nil;
    
    NSDictionary *properties = [applicationFilesDirectory resourceValuesForKeys:@[NSURLIsDirectoryKey] error:&error];
    
    if (!properties) {
        BOOL ok = NO;
        if ([error code] == NSFileReadNoSuchFileError) {
            ok = [fileManager createDirectoryAtPath:[applicationFilesDirectory path] withIntermediateDirectories:YES attributes:nil error:&error];
        }
        if (!ok) {
            [[NSApplication sharedApplication] presentError:error];
            return nil;
        }
    } else {
        if (![properties[NSURLIsDirectoryKey] boolValue]) {
            // Customize and localize this error.
            NSString *failureDescription = [NSString stringWithFormat:@"Expected a folder to store application data, found a file (%@).", [applicationFilesDirectory path]];
            
            NSMutableDictionary *dict = [NSMutableDictionary dictionary];
            [dict setValue:failureDescription forKey:NSLocalizedDescriptionKey];
            error = [NSError errorWithDomain:@"YOUR_ERROR_DOMAIN" code:101 userInfo:dict];
            
            [[NSApplication sharedApplication] presentError:error];
            return nil;
        }
    }
    
    NSURL *url = [applicationFilesDirectory URLByAppendingPathComponent:@"ProxyMenu.storedata"];
    NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:mom];
    if (![coordinator addPersistentStoreWithType:NSXMLStoreType configuration:nil URL:url options:nil error:&error]) {
        [[NSApplication sharedApplication] presentError:error];
        return nil;
    }
    _persistentStoreCoordinator = coordinator;
    
    return _persistentStoreCoordinator;
}

// Returns the managed object context for the application (which is already bound to the persistent store coordinator for the application.) 
- (NSManagedObjectContext *)managedObjectContext
{
    if (_managedObjectContext) {
        return _managedObjectContext;
    }
    
    NSPersistentStoreCoordinator *coordinator = [self persistentStoreCoordinator];
    if (!coordinator) {
        NSMutableDictionary *dict = [NSMutableDictionary dictionary];
        [dict setValue:@"Failed to initialize the store" forKey:NSLocalizedDescriptionKey];
        [dict setValue:@"There was an error building up the data file." forKey:NSLocalizedFailureReasonErrorKey];
        NSError *error = [NSError errorWithDomain:@"YOUR_ERROR_DOMAIN" code:9999 userInfo:dict];
        [[NSApplication sharedApplication] presentError:error];
        return nil;
    }
    _managedObjectContext = [[NSManagedObjectContext alloc] init];
    [_managedObjectContext setPersistentStoreCoordinator:coordinator];

    return _managedObjectContext;
}

// Returns the NSUndoManager for the application. In this case, the manager returned is that of the managed object context for the application.
- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
    return [[self managedObjectContext] undoManager];
}

// Performs the save action for the application, which is to send the save: message to the application's managed object context. Any encountered errors are presented to the user.
- (IBAction)saveAction:(id)sender
{
    NSError *error = nil;
    
    if (![[self managedObjectContext] commitEditing]) {
        NSLog(@"%@:%@ unable to commit editing before saving", [self class], NSStringFromSelector(_cmd));
    }
    
    if (![[self managedObjectContext] save:&error]) {
        [[NSApplication sharedApplication] presentError:error];
    }
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    // Save changes in the application's managed object context before the application terminates.
    
    if (!_managedObjectContext) {
        return NSTerminateNow;
    }
    
    if (![[self managedObjectContext] commitEditing]) {
        NSLog(@"%@:%@ unable to commit editing to terminate", [self class], NSStringFromSelector(_cmd));
        return NSTerminateCancel;
    }
    
    if (![[self managedObjectContext] hasChanges]) {
        return NSTerminateNow;
    }
    
    NSError *error = nil;
    if (![[self managedObjectContext] save:&error]) {

        // Customize this code block to include application-specific recovery steps.              
        BOOL result = [sender presentError:error];
        if (result) {
            return NSTerminateCancel;
        }

        NSString *question = NSLocalizedString(@"Could not save changes while quitting. Quit anyway?", @"Quit without saves error question message");
        NSString *info = NSLocalizedString(@"Quitting now will lose any changes you have made since the last successful save", @"Quit without saves error question info");
        NSString *quitButton = NSLocalizedString(@"Quit anyway", @"Quit anyway button title");
        NSString *cancelButton = NSLocalizedString(@"Cancel", @"Cancel button title");
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:question];
        [alert setInformativeText:info];
        [alert addButtonWithTitle:quitButton];
        [alert addButtonWithTitle:cancelButton];

        NSInteger answer = [alert runModal];
        
        if (answer == NSAlertAlternateReturn) {
            return NSTerminateCancel;
        }
    }

    return NSTerminateNow;
}

@end
