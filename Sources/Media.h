#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOBSD.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <string.h>
#include <sys/stat.h>
#include <fcntl.h>
#include "Bridge.h"

uint64_t mediaID(const char *name) {
    io_service_t media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault,0,name));
    if (!media) return 0;
    uint64_t id = 0;
    CFTypeRef whole = IORegistryEntryCreateCFProperty(media,CFSTR("Whole"),NULL,0);
    CFTypeRef removable = IORegistryEntryCreateCFProperty(media,CFSTR("Removable"),NULL,0);
    if (whole == kCFBooleanTrue && removable == kCFBooleanTrue && IOObjectConformsTo(media,"IOMedia"))
        IORegistryEntryGetRegistryEntryID(media,&id);
    if (whole) CFRelease(whole);
    if (removable) CFRelease(removable);
    IOObjectRelease(media);
    return id;
}
