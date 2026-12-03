#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

/* Fixed protocol between this disposable helper and the app, on inherited stdin/stdout. */
enum { SEND=1, RECEIVE=2, FLUSH=3, FINISH=4, BUTTONS=5, FLUSH_BUTTONS=6, DEPTH=512 };
typedef struct { uint8_t len, data[64]; } Report;
typedef struct { Report items[DEPTH]; unsigned first, used; bool overflow; } Queue;
static IOUSBDeviceInterface650 **device;
static IOUSBInterfaceInterface800 **interface;
static UInt8 pipeIn,pipeOut;
static bool captured, interfaceOpen, reading, stopped, unavailable;
static pthread_t thread;
static pthread_mutex_t lock=PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ready=PTHREAD_COND_INITIALIZER;
static Queue replies, buttons;
static bool knownPad, haveButtons;
static uint32_t lastButtons;

static void put(Queue *q, const uint8_t *p, unsigned n) {
    if (q->used==DEPTH) { q->overflow=true;return; }
    Report *slot=&q->items[(q->first+q->used)%DEPTH];
    slot->len=(uint8_t)n;memcpy(slot->data,p,n);q->used++;
    pthread_cond_signal(&ready);
}
static void *receiveUSB(void *unused) {
    (void)unused;
    for (;;) {
        pthread_mutex_lock(&lock);bool done=stopped;pthread_mutex_unlock(&lock);
        if (done) break;
        uint8_t bytes[64];UInt32 n=sizeof(bytes);
        IOReturn code=(*interface)->ReadPipe(interface,pipeIn,bytes,&n);
        pthread_mutex_lock(&lock);
        if (code!=kIOReturnSuccess) {
            unavailable=true;pthread_cond_broadcast(&ready);pthread_mutex_unlock(&lock);break;
        }
        if (n>=17 && (bytes[14]==0xa5 || (bytes[14]==0x5a && bytes[15]!=0xa5)) &&
            (bytes[15]==0x10 || (bytes[15]>=0x20 && bytes[15]<=0x2a) || bytes[15]==0x50)) {
            if (bytes[15]==0x10 && n>=27 && (bytes[16]==85 || bytes[16]==91 || bytes[16]==105)) knownPad=true;
            put(&replies,bytes,n);
        } else if (n>=20 && bytes[0]==0 && bytes[1]==20) {
            uint32_t mask=(uint32_t)bytes[17]|((uint32_t)bytes[18]<<8)|((uint32_t)bytes[19]<<16);
            if (!haveButtons || mask!=lastButtons) {put(&buttons,(const uint8_t *)&mask,4);haveButtons=true;lastButtons=mask;}
        }
        pthread_mutex_unlock(&lock);
    }
    return NULL;
}
static io_service_t findPad(void) {
    CFMutableDictionaryRef match=IOServiceMatching("IOUSBHostDevice");
    if (!match) return 0;
    int vendor=0x045e,product=0x028e;
    CFNumberRef v=CFNumberCreate(NULL,kCFNumberIntType,&vendor), p=CFNumberCreate(NULL,kCFNumberIntType,&product);
    CFDictionarySetValue(match,CFSTR("idVendor"),v);CFDictionarySetValue(match,CFSTR("idProduct"),p);
    CFRelease(v);CFRelease(p);
    io_iterator_t it=0;if (IOServiceGetMatchingServices(kIOMainPortDefault,match,&it)!=KERN_SUCCESS) return 0;
    io_service_t s,selected=0;
    while ((s=IOIteratorNext(it))) {
        CFTypeRef name=IORegistryEntryCreateCFProperty(s,CFSTR("USB Product Name"),NULL,0);
        bool wanted=name && CFGetTypeID(name)==CFStringGetTypeID() && CFEqual(name,CFSTR("Flydigi VADER4"));
        if (name) CFRelease(name);
        if (!wanted) {
            io_name_t registryName;
            wanted=IORegistryEntryGetName(s,registryName)==KERN_SUCCESS && !strcmp(registryName,"Flydigi VADER4");
        }
        if (!wanted) { IOObjectRelease(s);continue; }
        if (selected) { IOObjectRelease(s);IOObjectRelease(selected);selected=0;break; }
        selected=s;
    }
    IOObjectRelease(it);return selected;
}
static void *plugin(io_service_t s,CFUUIDRef client,CFUUIDRef api) {
    IOCFPlugInInterface **plug=NULL;SInt32 score=0;
    for (int i=0;i<5 && !plug;i++) {
        if (IOCreatePlugInInterfaceForService(s,client,kIOCFPlugInInterfaceID,&plug,&score)==kIOReturnSuccess && plug) break;
        usleep(1000);
    }
    if (!plug) return NULL;
    void *result=NULL;
    HRESULT status=(*plug)->QueryInterface(plug,CFUUIDGetUUIDBytes(api),(LPVOID *)&result);
    (*plug)->Release(plug);return status==S_OK ? result:NULL;
}
static int connectPad(void) {
    io_service_t s=findPad();if (!s) return 1;
    device=plugin(s,kIOUSBDeviceUserClientTypeID,kIOUSBDeviceInterfaceID650);IOObjectRelease(s);
    if (!device) return 2;
    IOReturn result=(*device)->USBDeviceOpenSeize(device);
    if (result!=kIOReturnSuccess && result!=kIOReturnExclusiveAccess) return 2;
    if ((*device)->USBDeviceReEnumerate(device,1u<<30)!=kIOReturnSuccess) return 3;
    captured=true;
    (*device)->USBDeviceClose(device);
    if ((*device)->USBDeviceOpenSeize(device)!=kIOReturnSuccess) return 3;
    UInt8 config=0;if ((*device)->GetConfiguration(device,&config)!=kIOReturnSuccess) return 4;
    if (!config && (*device)->SetConfiguration(device,1)!=kIOReturnSuccess) return 4;
    IOUSBFindInterfaceRequest request={kIOUSBFindInterfaceDontCare,kIOUSBFindInterfaceDontCare,kIOUSBFindInterfaceDontCare,kIOUSBFindInterfaceDontCare};
    io_iterator_t it=0;if ((*device)->CreateInterfaceIterator(device,&request,&it)!=kIOReturnSuccess) return 4;
    while ((s=IOIteratorNext(it))) {
        CFTypeRef number=IORegistryEntryCreateCFProperty(s,CFSTR("bInterfaceNumber"),NULL,0);
        int index=-1;if (number && CFGetTypeID(number)==CFNumberGetTypeID()) CFNumberGetValue(number,kCFNumberIntType,&index);
        if (number) CFRelease(number);
        if (index==0) interface=plugin(s,kIOUSBInterfaceUserClientTypeID,kIOUSBInterfaceInterfaceID800);
        IOObjectRelease(s);if (interface) break;
    }
    IOObjectRelease(it);
    if (!interface || (*interface)->USBInterfaceOpen(interface)!=kIOReturnSuccess) return 4;
    interfaceOpen=true;
    UInt8 count=0;(*interface)->GetNumEndpoints(interface,&count);
    for (unsigned i=1;i<=count;i++) {
        UInt8 direction,endpoint,type,interval;UInt16 length;
        if ((*interface)->GetPipeProperties(interface,(UInt8)i,&direction,&endpoint,&type,&length,&interval)!=kIOReturnSuccess) continue;
        if (type!=kUSBInterrupt || length<15) continue;
        if (direction==kUSBIn && endpoint==1) pipeIn=(UInt8)i;
        if (direction==kUSBOut && endpoint==5) pipeOut=(UInt8)i;
    }
    if (!pipeIn || !pipeOut) return 5;
    if (pthread_create(&thread,NULL,receiveUSB,NULL)!=0) return 5;
    reading=true;return 0;
}
static void releasePad(void) {
    if (reading) {
        pthread_mutex_lock(&lock);stopped=true;pthread_mutex_unlock(&lock);
        (*interface)->AbortPipe(interface,pipeIn);pthread_join(thread,NULL);
    }
    if (interface) { if (interfaceOpen) (*interface)->USBInterfaceClose(interface);(*interface)->Release(interface); }
    if (device) {
        if (captured) (*device)->USBDeviceReEnumerate(device,0);
        (*device)->USBDeviceClose(device);(*device)->Release(device);
    }
}
static bool allowed(const uint8_t *p) {
    uint8_t sum=0;for (int i=0;i<14;i++) sum+=p[i];
    if (p[0]!=0xa5 || (sum!=p[14] && p[14]!=0)) return false;
    if (p[1]==0x10 || p[1]==0x20) return true;
    pthread_mutex_lock(&lock);bool identified=knownPad;pthread_mutex_unlock(&lock);
    if (!identified) return false;
    switch (p[1]) {
        case 0x21:case 0x26:return p[2]<4;
        case 0x23:return p[2]==0 && p[3]==84 && p[4]==0xa0 && p[5]<4;
        case 0x28:return p[2]==0 && p[3]==50 && p[4]==0xa0 && p[5]<4;
        case 0x24:return p[12]==0xa0 && p[13]<84;
        case 0x29:return p[12]==0xa0 && p[13]<50;
        case 0x50:return p[2]==3 || (p[2]==5 && p[3]<4);
        default:return false;
    }
}
static void take(Queue *q, unsigned ms, uint8_t *out) {
    struct timespec limit;clock_gettime(CLOCK_REALTIME,&limit);
    limit.tv_nsec+=(long)(ms%1000)*1000000;limit.tv_sec+=ms/1000+limit.tv_nsec/1000000000;limit.tv_nsec%=1000000000;
    pthread_mutex_lock(&lock);
    while (!q->used && !unavailable && !q->overflow) {
        if (pthread_cond_timedwait(&ready,&lock,&limit)) break;
    }
    if (unavailable || q->overflow) out[0]=255;
    else if (q->used) {
        Report *item=&q->items[q->first];out[0]=item->len;memcpy(out+1,item->data,item->len);
        q->first=(q->first+1)%DEPTH;q->used--;
    }
    pthread_mutex_unlock(&lock);
}
static bool answer(const uint8_t *p) {return fwrite(p,1,65,stdout)==65 && fflush(stdout)==0;}
int main(int argc,char **argv) {
    if (argc!=2 || strcmp(argv[1],"--stdio") || geteuid()!=0) return 64;
    signal(SIGPIPE,SIG_IGN);
    uint8_t out[65]={0},in[18];
    int result=connectPad();out[0]=result ? 255:1;out[1]=(uint8_t)result;
    if (answer(out) && !result) {
        while (fread(in,1,sizeof(in),stdin)==sizeof(in)) {
            memset(out,0,sizeof(out));
            unsigned ms=((unsigned)in[1]|((unsigned)in[2]<<8));if (ms>6000) ms=6000;
            if (in[0]==FINISH) break;
            if (in[0]==SEND) {
                if (!allowed(in+3) || (*interface)->WritePipe(interface,pipeOut,in+3,15)!=kIOReturnSuccess) out[0]=255;
            } else if (in[0]==RECEIVE || in[0]==BUTTONS) take(in[0]==RECEIVE ? &replies:&buttons,ms,out);
            else if (in[0]==FLUSH || in[0]==FLUSH_BUTTONS) {
                Queue *q=in[0]==FLUSH ? &replies:&buttons;
                pthread_mutex_lock(&lock);q->first=0;q->used=0;q->overflow=false;
                if (in[0]==FLUSH_BUTTONS && haveButtons) put(q,(uint8_t *)&lastButtons,4);
                pthread_mutex_unlock(&lock);
            } else {out[0]=255;}
            if (!answer(out)) break;
        }
    }
    releasePad();return result ? 1:0;
}
