#include <linux/module.h>
#include <linux/usb.h>
extern struct usb_driver *const tether_rndis, *const tether_ncm;
int tether_core_init(void);

static int __init tether_init(void)
{
	int err = tether_core_init();
	if (!err)
		err = usb_register(tether_rndis);
	if (err)
		return err;
	err = usb_register(tether_ncm);
	if (err)
		usb_deregister(tether_rndis);
	return err;
}
static void __exit tether_exit(void)
{
	usb_deregister(tether_ncm);
	usb_deregister(tether_rndis);
}
module_init(tether_init);
module_exit(tether_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("USB tethering (RNDIS and CDC NCM) for the THEA1200");
