#include "HIDBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/hid/IOHIDLib.h>
#include <IOKit/hid/IOHIDKeys.h>
#include <stdlib.h>
#include <string.h>

typedef struct { int len; uint8_t data[64]; } FDReport;
struct FDLink {
    IOHIDDeviceRef device;
    CFRunLoopRef loop;
    int mode, recording, removed, overflow, start, used;
    uint32_t priorMask;
    int hasMask;
    uint8_t input[128];
    FDReport queue[384];
};

static void number(CFMutableDictionaryRef d, CFStringRef key, int n) {
    CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &n);
    CFDictionarySetValue(d,key,v); CFRelease(v);
}
static io_iterator_t matching(int mode) {
    CFMutableDictionaryRef m = IOServiceMatching("IOHIDDevice");
    if (!m) return 0;
    CFMutableDictionaryRef p = CFDictionaryCreateMutable(NULL,0,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(p, CFSTR(kIOHIDProductKey), CFSTR("Flydigi VADER4"));
    CFDictionarySetValue(p, CFSTR(kIOHIDTransportKey), CFSTR("USB"));
    number(p,CFSTR(kIOHIDVendorIDKey), mode == 1 ? 0x045e : 0x04b4);
    number(p,CFSTR(kIOHIDProductIDKey), mode == 1 ? 0x028e : 0x2412);
    number(p,CFSTR(kIOHIDPrimaryUsagePageKey), mode == 1 ? 1 : 0xffa0);
    number(p,CFSTR(kIOHIDPrimaryUsageKey), mode == 1 ? 5 : 1);
    CFDictionarySetValue(m,CFSTR(kIOPropertyMatchKey),p); CFRelease(p);
    io_iterator_t it=0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,m,&it) != KERN_SUCCESS) return 0;
    return it;
}
int fd_count(int mode) {
    io_iterator_t it=matching(mode); if (!it) return 0;
    int n=0; io_service_t s;
    while ((s=IOIteratorNext(it))) { n++; IOObjectRelease(s); }
    IOObjectRelease(it); return n;
}
static void removed(void *ctx, IOReturn result, void *sender) {
    (void)result; (void)sender; ((FDLink *)ctx)->removed=1;
}
static void received(void *ctx, IOReturn result, void *sender, IOHIDReportType type, uint32_t id, uint8_t *b, CFIndex len) {
    (void)sender; (void)id;
    FDLink *s=ctx;
    if (result!=kIOReturnSuccess || type!=kIOHIDReportTypeInput || len<3 || len>64) return;
    uint32_t mask=0;
    if (s->recording) {
        if (s->mode==1 && len>=20 && b[0]==0 && b[1]==20)
            mask=(uint32_t)b[17]|((uint32_t)b[18]<<8)|((uint32_t)b[19]<<16);
        else if (s->mode==2 && len>=16 && b[0]==4 && b[1]==0xfe)
            mask=(uint32_t)b[9]|((uint32_t)b[10]<<8)|((uint32_t)b[7]<<16)|((uint32_t)b[8]<<24);
        else return;
        if (s->hasMask && mask==s->priorMask) return;
        s->hasMask=1; s->priorMask=mask;
    } else if (b[0]!=4 || b[1]==0xfe) return;
    if (s->used==384) { s->overflow=1; return; }
    FDReport *r=&s->queue[(s->start+s->used)%384];
    if (s->recording) { r->len=4; memcpy(r->data,&mask,4); }
    else { r->len=(int)len; memcpy(r->data,b,(size_t)len); }
    s->used++;
}
FDLink *fd_open(int mode,int record_buttons) {
    if ((mode!=1 && mode!=2) || (mode==1 && !record_buttons)) return NULL;
    io_iterator_t it=matching(mode); if (!it) return NULL;
    io_service_t first=IOIteratorNext(it), second=IOIteratorNext(it);
    IOObjectRelease(it);
    if (second || !first) { if (first) IOObjectRelease(first); if (second) IOObjectRelease(second); return NULL; }
    IOHIDDeviceRef dev=IOHIDDeviceCreate(NULL,first); IOObjectRelease(first);
    if (!dev) return NULL;
    if (IOHIDDeviceOpen(dev,kIOHIDOptionsTypeNone)!=kIOReturnSuccess) { CFRelease(dev); return NULL; }
    FDLink *s=calloc(1,sizeof(*s));
    if (!s) { IOHIDDeviceClose(dev,0); CFRelease(dev); return NULL; }
    s->mode=mode; s->recording=record_buttons; s->device=dev; s->loop=(CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
    IOHIDDeviceRegisterRemovalCallback(dev,removed,s);
    IOHIDDeviceRegisterInputReportCallback(dev,s->input,sizeof(s->input),received,s);
    IOHIDDeviceScheduleWithRunLoop(dev,s->loop,kCFRunLoopDefaultMode);
    return s;
}
int fd_send(FDLink *s,const uint8_t *bytes,int count) {
    if (!s || s->removed || s->recording || count<2 || count>64 || bytes[0]!=5) return -1;
    return IOHIDDeviceSetReport(s->device,kIOHIDReportTypeOutput,5,bytes,count)==kIOReturnSuccess ? 0 : -1;
}
int fd_receive(FDLink *s,uint8_t *buf,int capacity,int ms) {
    if (!s || !buf || capacity<1) return -1;
    CFAbsoluteTime end=CFAbsoluteTimeGetCurrent()+ms/1000.0;
    while (!s->used && !s->removed && !s->overflow) {
        double left=end-CFAbsoluteTimeGetCurrent(); if (left<=0) return 0;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,left,1);
    }
    if (s->removed || s->overflow) return -1;
    FDReport *r=&s->queue[s->start]; if (capacity<r->len) return -1;
    int len=r->len; memcpy(buf,r->data,(size_t)len);
    s->start=(s->start+1)%384; s->used--; return len;
}
void fd_drain(FDLink *s) {
    if (!s) return;
    // Flush both scheduled IOKit callbacks and our own queue. Bound this even on a 1 kHz receiver.
    CFAbsoluteTime start=CFAbsoluteTimeGetCurrent();
    while (CFAbsoluteTimeGetCurrent()-start < 0.008 && CFRunLoopRunInMode(kCFRunLoopDefaultMode,0,1)==kCFRunLoopRunHandledSource) {}
    s->start=0; s->used=0; s->overflow=0;
}
void fd_close(FDLink *s) {
    if (!s) return;
    IOHIDDeviceUnscheduleFromRunLoop(s->device,s->loop,kCFRunLoopDefaultMode);
    IOHIDDeviceClose(s->device,kIOHIDOptionsTypeNone);
    CFRelease(s->device); CFRelease(s->loop); free(s);
}
