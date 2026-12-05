KERNELRELEASE ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KERNELRELEASE)/build
PWD := $(CURDIR)

.PHONY: all modules clean

all: modules

modules:
	$(MAKE) -C $(KDIR) M=$(PWD)/aic8800_fdrv CONFIG_PLATFORM_UBUNTU=y modules
	$(MAKE) -C $(KDIR) M=$(PWD)/aic_btusb CONFIG_PLATFORM_UBUNTU=y modules

clean:
	$(MAKE) -C $(KDIR) M=$(PWD)/aic8800_fdrv clean || true
	$(MAKE) -C $(KDIR) M=$(PWD)/aic_btusb clean || true
