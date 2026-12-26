/* Only the descriptor parsing is used; its driver is not registered. */
#include "wrap.h"
#define CONFIG_USB_NET_RNDIS_HOST_MODULE 1
#define module_usb_driver(d) \
	static struct usb_driver *const unused_driver __maybe_unused = &d
#include "../../drivers/net/usb/cdc_ether.c"
