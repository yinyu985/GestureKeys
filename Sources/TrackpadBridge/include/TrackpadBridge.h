#pragma once
#include <stdint.h>

typedef struct { int32_t id; float x, y; } GKContact;
typedef void (^GKFrameHandler)(const GKContact *contacts, int count, double time, double aspectRatio, double heightMM);
// Start and stop on the main thread. The handler runs on the device callback thread.
typedef enum { GKReady, GKNoDevice, GKUnsupported, GKStartFailed } GKTrackpadStatus;
GKTrackpadStatus GKStartTrackpad(GKFrameHandler handler);
void GKStopTrackpad(void);
int GKTrackpadZoomEnabled(void);
