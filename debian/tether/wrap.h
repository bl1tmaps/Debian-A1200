/* Everything is linked into one module: nothing exported, one init. */
#include <linux/module.h>
#include <linux/usb.h>
#undef EXPORT_SYMBOL
#undef EXPORT_SYMBOL_GPL
#define EXPORT_SYMBOL(x)
#define EXPORT_SYMBOL_GPL(x)
#undef module_init
#undef module_exit
#define module_init(f)
#define module_exit(f)
#undef module_usb_driver
#undef MODULE_DEVICE_TABLE
#define MODULE_DEVICE_TABLE(type, name)
