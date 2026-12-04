# usb_f_uvcb: copia della funzione gadget UVC del kernel 6.12 con streaming bulk (per dummy_hcd), registrata come
# "uvcb" per convivere con la "uvc" compilata nel GKI. Compilare con make -C <kernel> M=$(pwd) modules.
obj-m := usb_f_uvcb.o
usb_f_uvcb-y := f_uvc.o uvc_queue.o uvc_v4l2.o uvc_video.o uvc_configfs.o
ccflags-y := -I$(srctree)/drivers/usb/gadget -I$(srctree)/drivers/usb/gadget/function
