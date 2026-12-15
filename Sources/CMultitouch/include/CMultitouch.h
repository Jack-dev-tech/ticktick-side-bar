#pragma once

// Layout of Apple's private MultitouchSupport touch record (from OpenMultitouchSupport, MIT).
typedef struct { float x; float y; } MTPoint;
typedef struct { MTPoint position; MTPoint velocity; } MTVector;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;          // 3 = making touch, 4 = touching (see TBTouchIsDown)
    int fingerId;
    int handId;
    MTVector normalized; // 0...1, origin bottom-left of the trackpad
    float total;
    float pressure;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;
    int field14;
    int field15;
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef void (*MTFrameCallbackFunction)(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame);

/// Loads MultitouchSupport at runtime and registers `callback` on every multitouch device.
/// Returns the number of devices, or -1 if the framework or its symbols are missing.
int TBMultitouchStart(MTFrameCallbackFunction callback);
/// Unregisters and stops all devices registered by TBMultitouchStart.
void TBMultitouchStop(void);
