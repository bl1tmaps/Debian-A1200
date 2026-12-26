#include "wrap.h"
#define module_usb_driver(d) struct usb_driver *const tether_ncm = &d
#include "../../drivers/net/usb/cdc_ncm.c"
