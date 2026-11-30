/* A plain window that stands in for the first-start window, to find out which way of handing the
 * process over to the game keeps macOS's game label (Game Mode). Not the app's window: the UI kit
 * replaces this program, and only applauncher.c and applauncher_handover.h stay.
 *
 *     clang -fobjc-arc -O2 -I.. -framework Cocoa -o X.app/Contents/MacOS/handover handover.m
 *
 * The launcher (applauncher.c) becomes this program when the gate says so. A button for each way:
 *
 *     exec     applauncher_play: this process becomes the launcher again, then the game
 *     reopen   the same bundle is opened again through Launch Services with APPLAUNCHER_PLAY in
 *              its environment, and this process ends
 *     spawn    the launcher is started as a child with APPLAUNCHER_PLAY, and this process hides
 *              and waits for it
 *
 * For runs nobody clicks in (environment):
 *     HANDOVER=exec|reopen|spawn     which way the automatic press takes
 *     HANDOVER_AUTOPLAY=2            press it after that many seconds
 *     HANDOVER_CORNER=1              a small window in the screen's top left corner
 *     HANDOVER_GATE=/file            made when play is pressed: the launcher's gate file, so that
 *                                    the next opening goes to the game at once (what the real
 *                                    window's import does when the data is in place)
 *     HANDOVER_LOG=/file             a line for each step, with the time and the pid */
#import <Cocoa/Cocoa.h>
#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>

#include "applauncher_handover.h"

extern char **environ;
static char **start_argv;

static void note(NSString *text)
{
    const char *path = getenv("HANDOVER_LOG");
    FILE *file = path ? fopen(path, "a") : NULL;
    NSDateFormatter *format = [NSDateFormatter new];

    format.dateFormat = @"HH:mm:ss.SSS";
    if (file)
    {
        fprintf(file, "%s pid %d handover: %s\n", [format stringFromDate:[NSDate date]].UTF8String, getpid(), text.UTF8String);
        fclose(file);
    }
}

@interface Handover : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property NSWindow *window;
@end

@implementation Handover

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    BOOL corner = getenv("HANDOVER_CORNER") != NULL;
    NSRect frame = corner ? NSMakeRect(0, 0, 300, 150) : NSMakeRect(0, 0, 480, 240);
    NSArray<NSString *> *ways = @[@"exec", @"reopen"]; /* spawn loses the label: automatic runs only */
    NSString *name = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"] ?: @"Game";

    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = [name stringByAppendingString:@": first start (prototype)"];
    self.window.releasedWhenClosed = NO;
    self.window.delegate = self;
    for (NSUInteger i = 0; i < ways.count; i++)
    {
        NSButton *button = [NSButton buttonWithTitle:[@"Play: " stringByAppendingString:ways[i]] target:self action:@selector(pressed:)];

        button.tag = (NSInteger)i;
        button.frame = NSMakeRect(20, frame.size.height - 50 - 40 * i, frame.size.width - 40, 32);
        [self.window.contentView addSubview:button];
    }
    if (corner)
    {
        NSRect screen = [NSScreen mainScreen].visibleFrame;
        [self.window setFrameTopLeftPoint:NSMakePoint(NSMinX(screen) + 8, NSMaxY(screen) - 8)];
        [self.window orderFrontRegardless]; /* shown, and the app in front stays in front */
    }
    else
    {
        [self.window center];
        [self.window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        note(@"activated");
    }
    note([NSString stringWithFormat:@"the window is up (option held: %d, front app: %@)",
          ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0,
          [NSWorkspace sharedWorkspace].frontmostApplication.bundleIdentifier]);

    if (getenv("HANDOVER_AUTOPLAY"))
    {
        NSString *way = getenv("HANDOVER") ? @(getenv("HANDOVER")) : @"exec";
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(atof(getenv("HANDOVER_AUTOPLAY")) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self play:way]; });
    }
}

- (void)pressed:(NSButton *)button
{
    [self play:@[@"exec", @"reopen"][(NSUInteger)button.tag]];
}

/* NO: the hand-over takes the window off the screen, and an app that ends itself when its last
 * window goes would race the hand-over (the first test's reopen and spawn runs lost that race:
 * the process was gone before its own next step). The close button ends the app by itself. */
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (void)windowWillClose:(NSNotification *)notification
{
    [NSApp terminate:nil];
}

- (void)play:(NSString *)way
{
    note([@"play: " stringByAppendingString:way]);
    if (getenv("HANDOVER_GATE")) close(open(getenv("HANDOVER_GATE"), O_WRONLY | O_CREAT, 0644));
    if ([way isEqualToString:@"exec"])
    {
        /* at once, from wherever play was pressed: the exec ends the window with the process's
         * old image, and nothing may run between the decision and the exec */
        applauncher_play(start_argv);
        note([NSString stringWithFormat:@"exec failed: %s", strerror(errno)]);
        [NSApp terminate:nil];
    }
    else if ([way isEqualToString:@"reopen"])
    {
        NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
        NSMutableDictionary *environment = [NSMutableDictionary dictionary];
        NSMutableArray *arguments = [NSMutableArray array];

        /* a program opened by Launch Services does not get this process's environment: what the
         * game is to see is handed over by name */
        for (char **e = environ; *e; e++)
        {
            NSString *pair = @(*e);
            NSRange equals = [pair rangeOfString:@"="];
            NSString *key = [pair substringToIndex:equals.location];

            if ([key hasPrefix:@"GLMT_"] || [key hasPrefix:@"SDL_"] || [key hasPrefix:@"Q1_"] || [key hasPrefix:@"Q2_"] || [key hasPrefix:@"HANDOVER"])
                environment[key] = [pair substringFromIndex:equals.location + 1];
        }
        environment[@"APPLAUNCHER_PLAY"] = @"1";
        for (char **a = start_argv + 1; *a; a++) [arguments addObject:@(*a)];
        configuration.environment = environment;
        configuration.arguments = arguments;
        configuration.createsNewApplicationInstance = YES;
        configuration.activates = getenv("HANDOVER_CORNER") == NULL;
        [self.window orderOut:nil];
        [[NSWorkspace sharedWorkspace] openApplicationAtURL:[NSBundle mainBundle].bundleURL
                                              configuration:configuration
                                          completionHandler:^(NSRunningApplication *app, NSError *error) {
            note(error ? [@"reopen failed: " stringByAppendingString:error.localizedDescription]
                       : [NSString stringWithFormat:@"reopened as pid %d", app.processIdentifier]);
            dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
        }];
    }
    else
    {
        pid_t child;
        const char *launcher = getenv("APPLAUNCHER_EXECUTABLE");

        setenv("APPLAUNCHER_PLAY", "1", 1);
        [self.window orderOut:nil];
        if (!launcher || posix_spawn(&child, launcher, NULL, NULL, start_argv, environ))
        {
            note(@"spawn failed");
            [NSApp terminate:nil];
            return;
        }
        note([NSString stringWithFormat:@"spawned pid %d", child]);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            int status;
            waitpid(child, &status, 0);
            note(@"the child ended");
            dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
        });
    }
}

@end

int main(int argc, char **argv)
{
    (void)argc;
    start_argv = argv;
    @autoreleasepool
    {
        Handover *delegate = [Handover new];
        NSApplication *app = [NSApplication sharedApplication];

        note([NSString stringWithFormat:@"started (as the launcher's window: %d)", applauncher_is_window()]);
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
