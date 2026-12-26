#include "wrap.h"
#include <linux/mii.h>
/* Tethered phones have no MII transceiver, so do without mii.ko. */
#define mii_link_ok(m)		1
#define mii_nway_restart(m)	(-EOPNOTSUPP)
#define mii_ethtool_gset(m, c)	(-EOPNOTSUPP)
#define mii_ethtool_sset(m, c)	(-EOPNOTSUPP)
/* usbnet picks its fallback MAC address here. */
#undef module_init
#define module_init(f) int __init tether_core_init(void) { return f(); }
#include "../../drivers/net/usb/usbnet.c"
