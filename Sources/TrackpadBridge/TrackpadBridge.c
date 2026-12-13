#include "TrackpadBridge.h"
#include <Block.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>

// Private MultitouchSupport frame ABI. Keep it out of the Swift model and load it only on demand.
// Layout reference: github.com/Kyome22/OpenMultitouchSupport, Framework/OpenMultitouchSupportXCF/OpenMTInternal.h
typedef struct { float x, y, vx, vy; } Vector;
typedef struct {
    int frame;
    double timestamp;
    int identifier, state, finger, hand;
    Vector normalized;
    float total, pressure, angle, major, minor;
    Vector absolute;
    int reserved[2];
    float density;
} RawContact;
_Static_assert(sizeof(RawContact) == 96 && offsetof(RawContact, normalized) == 32, "Unexpected touch ABI");
typedef void (*RawCallback)(void *, RawContact *, int, double, int);

static struct {
    void *(*create)(void);
    bool (*builtIn)(void *);
    int (*dimensions)(void *, int *, int *);
    int (*start)(void *, int);
    int (*stop)(void *);
    void (*release)(void *);
    void (*subscribe)(void *, RawCallback);
    void (*unsubscribe)(void *, RawCallback);
} api;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static void *device;
static GKFrameHandler receiver;
static bool waitingForNewTouch;
static double aspectRatio, heightMM;

static void loadAPI(void) {
    void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LOCAL | RTLD_LAZY);
    if (!lib) return;
    api.create = dlsym(lib, "MTDeviceCreateDefault");
    api.builtIn = dlsym(lib, "MTDeviceIsBuiltIn");
    api.dimensions = dlsym(lib, "MTDeviceGetSensorSurfaceDimensions");
    api.start = dlsym(lib, "MTDeviceStart");
    api.stop = dlsym(lib, "MTDeviceStop");
    api.release = dlsym(lib, "MTDeviceRelease");
    api.subscribe = dlsym(lib, "MTRegisterContactFrameCallback");
    api.unsubscribe = dlsym(lib, "MTUnregisterContactFrameCallback");
}

static void frame(void *source, RawContact *raw, int count, double timestamp, int number) {
    GKContact active[5];
    int n = 0;
    bool allNew = true;
    // Five active contacts deliberately cancel a recognizer session.
    if (count < 0 || count > 32 || (count && !raw)) return;
    for (int i = 0; i < count && n < 5; i++) {
        if (raw[i].state == 4) allNew = false;
        if (raw[i].state == 3 || raw[i].state == 4)
            active[n++] = (GKContact){ raw[i].identifier, raw[i].normalized.x, 1 - raw[i].normalized.y };
    }
    pthread_mutex_lock(&mutex);
    if (source == device && receiver) {
        if (n == 0 || allNew) waitingForNewTouch = false;
        if (!waitingForNewTouch) receiver(active, n, timestamp, aspectRatio, heightMM);
    }
    pthread_mutex_unlock(&mutex);
}

GKTrackpadStatus GKStartTrackpad(GKFrameHandler handler) {
    pthread_once(&once, loadAPI);
    if (!api.create || !api.builtIn || !api.start || !api.stop || !api.release || !api.subscribe || !api.unsubscribe)
        return GKUnsupported;
    if (device) return GKReady;
    void *candidate = api.create();
    if (!candidate) return GKNoDevice;
    if (!api.builtIn(candidate)) {
        api.release(candidate);
        return GKNoDevice;
    }
    int width = 0, height = 0;
    double ratio = 1;
    if (api.dimensions && api.dimensions(candidate, &width, &height) == 0 && width > 0 && height > 0)
        ratio = (double)width / height;
    pthread_mutex_lock(&mutex);
    aspectRatio = ratio >= 0.8 && ratio <= 2.5 ? ratio : 1;
    // Sensor surface dimensions are in hundredths of a millimetre.
    heightMM = height >= 4000 && height <= 15000 ? height / 100.0 : 80;
    device = candidate;
    waitingForNewTouch = true;
    receiver = Block_copy(handler);
    pthread_mutex_unlock(&mutex);
    api.subscribe(candidate, frame);
    if (api.start(candidate, 0) == 0) return GKReady;
    GKStopTrackpad();
    return GKStartFailed;
}

void GKStopTrackpad(void) {
    pthread_mutex_lock(&mutex);
    void *old = device;
    device = NULL;
    if (receiver) Block_release(receiver);
    receiver = NULL;
    pthread_mutex_unlock(&mutex);
    if (old) {
        api.unsubscribe(old, frame);
        api.stop(old);
        api.release(old);
    }
}
