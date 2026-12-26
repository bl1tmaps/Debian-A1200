#include "wrap.h"
#define module_usb_driver(d) struct usb_driver *const tether_rndis = &d
#include "../../drivers/net/usb/rndis_host.c"
