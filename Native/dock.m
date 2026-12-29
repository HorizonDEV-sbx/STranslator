// Libreria caricata nei processi Wine di STranslator (DYLD_INSERT_LIBRARIES).
// Steam è fatto di più processi e ognuno metterebbe la propria icona nel Dock.
// Qui i processi di Steam e gli installer diventano app "accessorie": le finestre funzionano, l'icona non c'è.
// I giochi non vengono toccati e tengono la loro icona.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sys/sysctl.h>

enum { regular = 0, accessory = 1 }; // NSApplicationActivationPolicy: AppKit non va caricato in wineserver

/// Nome del programma Windows. Wine riscrive gli argomenti del processo con il percorso C:\...\nome.exe
static NSString *programName(void) {
    int mib[] = {CTL_KERN, KERN_PROCARGS2, getpid()};
    size_t size = 0;
    if (sysctl(mib, 3, NULL, &size, NULL, 0) || size <= sizeof(int)) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (sysctl(mib, 3, data.mutableBytes, &size, NULL, 0) || size <= sizeof(int)) return nil;
    NSString *text = [[NSString alloc] initWithBytes:(char *)data.bytes + sizeof(int) length:size - sizeof(int) encoding:NSISOLatin1StringEncoding];
    NSRange exe = [text rangeOfString:@".exe" options:NSCaseInsensitiveSearch];
    if (exe.location == NSNotFound) return nil;
    NSString *path = [text substringToIndex:NSMaxRange(exe)];
    NSRange slash = [path rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\\/"] options:NSBackwardsSearch];
    return (slash.location == NSNotFound ? path : [path substringFromIndex:NSMaxRange(slash)]).lowercaseString;
}

static BOOL hidden(void) {
    static BOOL result;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *name = programName();
        for (NSString *prefix in @[@"steam.exe", @"steamwebhelper", @"steamservice", @"steamerrorreporter", @"gameoverlayui",
                                   @"vc_redist", @"vcredist", @"dxsetup"])
            if ([name hasPrefix:prefix]) result = YES;
    });
    return result;
}

static BOOL (*originalSet)(id, SEL, NSInteger);
static NSInteger (*originalGet)(id, SEL);
static BOOL converted;

static BOOL setPolicy(id self, SEL command, NSInteger policy) {
    if (policy != regular || !hidden()) return originalSet(self, command, policy);
    converted = YES;
    return originalSet(self, command, accessory);
}

/// winemac chiede "sei già un'app normale?": rispondere di sì evita che ripeta la conversione a ogni finestra.
static NSInteger getPolicy(id self, SEL command) {
    return converted ? regular : originalGet(self, command);
}

static void install(void) {
    static dispatch_once_t once;
    Class app = objc_getClass("NSApplication");
    if (!app) return;
    dispatch_once(&once, ^{
        Method set = class_getInstanceMethod(app, sel_registerName("setActivationPolicy:"));
        Method get = class_getInstanceMethod(app, sel_registerName("activationPolicy"));
        if (!set || !get) return;
        originalGet = (void *)method_getImplementation(get);
        originalSet = (void *)method_getImplementation(set);
        method_setImplementation(get, (IMP)getPolicy);
        method_setImplementation(set, (IMP)setPolicy);
    });
}

// AppKit viene caricato più tardi, insieme a winemac.so. winemac crea una sorgente per il run loop
// prima di mostrare qualsiasi finestra: è il momento giusto per agire.
static CFRunLoopSourceRef createSource(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    install();
    return CFRunLoopSourceCreate(allocator, order, context);
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *new, *old; } interpose[] = {
    {createSource, CFRunLoopSourceCreate}
};
