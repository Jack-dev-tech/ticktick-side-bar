#include "CMultitouch.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

typedef CFMutableArrayRef (*CreateListFn)(void);
typedef void (*RegisterFn)(MTDeviceRef, MTFrameCallbackFunction);
typedef int (*StartFn)(MTDeviceRef, int);
typedef int (*StopFn)(MTDeviceRef);

static CFMutableArrayRef gDevices = NULL;
static MTFrameCallbackFunction gCallback = NULL;

static void *mtSymbol(const char *name) {
    static void *handle = NULL;
    if (!handle) handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    return handle ? dlsym(handle, name) : NULL;
}

int TBMultitouchStart(MTFrameCallbackFunction callback) {
    TBMultitouchStop();
    CreateListFn createList = (CreateListFn)mtSymbol("MTDeviceCreateList");
    RegisterFn registerCallback = (RegisterFn)mtSymbol("MTRegisterContactFrameCallback");
    StartFn start = (StartFn)mtSymbol("MTDeviceStart");
    if (!createList || !registerCallback || !start) return -1;

    gDevices = createList();
    if (!gDevices) return 0;
    gCallback = callback;
    CFIndex count = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        registerCallback(device, callback);
        start(device, 0);
    }
    return (int)count;
}

void TBMultitouchStop(void) {
    if (!gDevices) return;
    RegisterFn unregisterCallback = (RegisterFn)mtSymbol("MTUnregisterContactFrameCallback");
    StopFn stop = (StopFn)mtSymbol("MTDeviceStop");
    CFIndex count = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        if (unregisterCallback && gCallback) unregisterCallback(device, gCallback);
        if (stop) stop(device);
    }
    CFRelease(gDevices);
    gDevices = NULL;
    gCallback = NULL;
}
