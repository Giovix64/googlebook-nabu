// Carica un driver Vulkan (ICD) direttamente e stampa le GPU che vede.
// Uso: vktest /percorso/libvulkan_xxx.so
#include <dlfcn.h>
#include <stdio.h>
#include <stdint.h>
#include <vulkan/vulkan.h>
/* interfaccia HAL Android (hardware.h / hwvulkan.h) ridotta al minimo */
struct hw_module_t; struct hw_device_t;
typedef struct { int (*open)(const struct hw_module_t *, const char *, struct hw_device_t **); } hw_module_methods_t;
struct hw_module_t { uint32_t tag; uint16_t mav, hav; const char *id, *name, *author; hw_module_methods_t *methods; void *dso; uintptr_t reserved[25]; };
struct hw_device_t { uint32_t tag, version; struct hw_module_t *module; uint64_t reserved[12]; int (*close)(struct hw_device_t *); };
typedef struct { struct hw_device_t common; PFN_vkEnumerateInstanceExtensionProperties eie; PFN_vkCreateInstance ci; PFN_vkGetInstanceProcAddr gipa; } hwvulkan_device_t;
int main(int argc, char **argv) {
    void *h = dlopen(argv[1], RTLD_NOW);
    if (!h) { printf("dlopen: %s\n", dlerror()); return 1; }
    struct hw_module_t *m = dlsym(h, "HMI");
    if (!m) { printf("manca HMI\n"); return 1; }
    hwvulkan_device_t *dev = NULL;
    if (m->methods->open(m, "vk0", (struct hw_device_t **)&dev) || !dev) { printf("open vk0 fallita\n"); return 1; }
    PFN_vkGetInstanceProcAddr gipa = dev->gipa;
    PFN_vkCreateInstance ci = dev->ci;
    VkApplicationInfo ai = { VK_STRUCTURE_TYPE_APPLICATION_INFO, NULL, "vktest", 1, NULL, 0, VK_API_VERSION_1_1 };
    VkInstanceCreateInfo ii = { VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, NULL, 0, &ai, 0, NULL, 0, NULL };
    VkInstance inst; VkResult r = ci(&ii, NULL, &inst);
    printf("vkCreateInstance = %d\n", r); if (r) return 1;
    PFN_vkEnumeratePhysicalDevices epd = (PFN_vkEnumeratePhysicalDevices)gipa(inst, "vkEnumeratePhysicalDevices");
    PFN_vkGetPhysicalDeviceProperties gpp = (PFN_vkGetPhysicalDeviceProperties)gipa(inst, "vkGetPhysicalDeviceProperties");
    PFN_vkGetPhysicalDeviceQueueFamilyProperties gqf = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)gipa(inst, "vkGetPhysicalDeviceQueueFamilyProperties");
    uint32_t n = 4; VkPhysicalDevice pd[4]; r = epd(inst, &n, pd);
    printf("GPU trovate: %u (r=%d)\n", n, r);
    for (uint32_t i = 0; i < n; i++) {
        VkPhysicalDeviceProperties p; gpp(pd[i], &p);
        uint32_t q = 8; VkQueueFamilyProperties qf[8]; gqf(pd[i], &q, qf);
        printf("  %s, Vulkan %u.%u.%u, code nella famiglia 0: %u\n", p.deviceName,
               VK_VERSION_MAJOR(p.apiVersion), VK_VERSION_MINOR(p.apiVersion), VK_VERSION_PATCH(p.apiVersion), qf[0].queueCount);
    }
    return 0;
}
