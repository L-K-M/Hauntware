// The back buffer cache fixture shared by the four products. Each
// product's scripts/test-macos-surface-cache.sh compiles this file with its
// controller named by FIXTURE_CONTROLLER_HEADER and
// FIXTURE_CONTROLLER_CLASS (scripts/macos-native-fixtures.sh).
// Initializing the controller class installs its back buffer size guard;
// FIXTURE_USE_CONTROLLER=0 (--stock-engine) leaves the bundled engine's
// cache as shipped and must fail while the engine has
// flutter/flutter#185394 (Séance's docs/macos-surface-cache-crash.md).
//
// The checks drive the engine's own FlutterBackBufferCache and
// FlutterSurfaceManager with real IOSurface-backed surfaces. They start no
// Dart application, open no window and present nothing. The cache decides
// by size and use only, so the checks hold without a Metal device too.
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#if FIXTURE_USE_CONTROLLER
#import FIXTURE_CONTROLLER_HEADER
#endif

static void require(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

// The engine's private interfaces, declared as protocols: AppKit declares
// several size properties, which makes an NSObject category ambiguous.
@protocol FixtureSurface <NSObject>
- (instancetype)initWithSize:(CGSize)size
                      device:(id<MTLDevice>)device
             enableWideGamut:(BOOL)enableWideGamut;
@property(nonatomic, readonly) CGSize size;
@property(nonatomic) BOOL isInUseOverride;
@end

@protocol FixtureBackBufferCache <NSObject>
- (id<FixtureSurface>)removeSurfaceForSize:(CGSize)size;
- (void)returnSurfaces:(NSArray<id<FixtureSurface>> *)surfaces;
@end

@protocol FixtureSurfaceManager <NSObject>
- (instancetype)initWithDevice:(id<MTLDevice>)device
                  commandQueue:(id<MTLCommandQueue>)commandQueue
                         layer:(CALayer *)containingLayer
                      delegate:(id)delegate
                     wideGamut:(BOOL)wideGamut;
- (id<FixtureSurface>)surfaceForSize:(CGSize)size;
@property(nonatomic, readonly) id<FixtureBackBufferCache> backBufferCache;
@end

static const CGSize kSizeA = {100, 100};
static const CGSize kSizeB = {50, 50};

static Class engineClass(NSString *name) {
  Class found = NSClassFromString(name);
  require(found != Nil, [NSString stringWithFormat:@"Bundled Flutter has %@", name]);
  return found;
}

static id<FixtureSurface> makeSurface(CGSize size, id<MTLDevice> device) {
  return [(id<FixtureSurface>)[engineClass(@"FlutterSurface") alloc]
      initWithSize:size
            device:device
   enableWideGamut:NO];
}

static NSString *describe(CGSize size) {
  return [NSString stringWithFormat:@"%.0fx%.0f", size.width, size.height];
}

// Replays what presenting does to the cache, where each present returns
// the previous front surfaces: the frame size goes A, B, A while the window
// server still holds the first A surface. The cache is left holding that
// surface and the idle B surface, the state in which the stock cache hands
// the B surface to the next request for A.
static void mixSizes(id<FixtureBackBufferCache> cache, id<MTLDevice> device) {
  id<FixtureSurface> heldA = makeSurface(kSizeA, device);
  heldA.isInUseOverride = YES;

  require([cache removeSurfaceForSize:kSizeB] == nil,
          @"An empty cache has no surface for B");
  id<FixtureSurface> frontB = makeSurface(kSizeB, device);
  [cache returnSurfaces:@[ heldA ]];

  require([cache removeSurfaceForSize:kSizeA] == nil,
          @"A surface the window server holds is not reused");
  [cache returnSurfaces:@[ frontB ]];
}

static void checkCacheRefusesOtherSize(id<MTLDevice> device) {
  id<FixtureBackBufferCache> cache =
      [[engineClass(@"FlutterBackBufferCache") alloc] init];
  mixSizes(cache, device);

  id<FixtureSurface> handed = [cache removeSurfaceForSize:kSizeA];
  require(handed == nil || CGSizeEqualToSize(handed.size, kSizeA),
          [NSString stringWithFormat:
                        @"The cache hands a %@ surface to a %@ request "
                        @"(flutter/flutter#185394)",
                        describe(handed.size), describe(kSizeA)]);
  NSLog(@"PASS: the cache refuses a surface of another size");
}

static void checkManagerAllocatesRequestedSize(id<MTLDevice> device) {
  // Never presented to, so the weakly held delegate is never consulted.
  NSObject *delegate = [[NSObject alloc] init];
  id<FixtureSurfaceManager> manager =
      [(id<FixtureSurfaceManager>)[engineClass(@"FlutterSurfaceManager") alloc]
          initWithDevice:device
            commandQueue:[device newCommandQueue]
                   layer:[CALayer layer]
                delegate:delegate
               wideGamut:NO];
  mixSizes(manager.backBufferCache, device);

  id<FixtureSurface> surface = [manager surfaceForSize:kSizeA];
  require(surface != nil && CGSizeEqualToSize(surface.size, kSizeA),
          [NSString stringWithFormat:
                        @"The surface manager returns a %@ surface for a %@ frame",
                        describe(surface.size), describe(kSizeA)]);
  NSLog(@"PASS: the surface manager allocates the requested size instead");
}

static void checkCacheReusesSameSize(id<MTLDevice> device) {
  id<FixtureBackBufferCache> cache =
      [[engineClass(@"FlutterBackBufferCache") alloc] init];
  id<FixtureSurface> idleA = makeSurface(kSizeA, device);
  [cache returnSurfaces:@[ idleA ]];

  require([cache removeSurfaceForSize:kSizeA] == idleA,
          @"An idle surface of the requested size is still reused");
  NSLog(@"PASS: an idle surface of the requested size is still reused");
}

int main(void) {
  @autoreleasepool {
#if FIXTURE_USE_CONTROLLER
    // The app installs the guard by initializing this class before its
    // first Flutter view.
    (void)[FIXTURE_CONTROLLER_CLASS class];
#endif
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    checkCacheRefusesOtherSize(device);
    checkManagerAllocatesRequestedSize(device);
    checkCacheReusesSameSize(device);
  }
  return 0;
}
