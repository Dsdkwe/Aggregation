/* vk_probe.c — 直接用 dlopen 加载 PanVK ICD（libvulkan_panfrost.so），
 * 跳过 Vulkan loader / AdrenoTools，做最小 smoke test：
 *   1) dlopen + vk_icdGetInstanceProcAddr
 *   2) vkCreateInstance
 *   3) vkEnumeratePhysicalDevices + properties
 *   4) vkCreateDevice + 1MB VkBuffer + VkDeviceMemory 绑定
 * 只读探测 + 少量驱动内部分配，不写文件。
 */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

typedef PFN_vkVoidFunction(VKAPI_PTR *pfn_gipa)(VkInstance, const char *);

typedef PFN_vkCreateInstance pfn_ci;
typedef PFN_vkEnumerateInstanceVersion pfn_eiv;
#define LOAD(inst, name, type) \
  type fn = (type)gipa((inst), name); \
  if (!fn) { printf("MISSING %s\n", name); }

int main(int argc, char **argv) {
  const char *so = argc > 1 ? argv[1] : "/data/local/tmp/kv/libvulkan_panfrost.so";
  void *h = dlopen(so, RTLD_NOW | RTLD_LOCAL);
  if (!h) { printf("DLOPEN-FAIL %s\n", dlerror()); return 1; }
  printf("DLOPEN-OK %s\n", so);
  pfn_gipa gipa = (pfn_gipa)dlsym(h, "vk_icdGetInstanceProcAddr");
  if (!gipa) { printf("NO-ICD-ENTRY %s\n", dlerror()); return 1; }
  pfn_eiv eiv = (pfn_eiv)gipa(NULL, "vkEnumerateInstanceVersion");
  if (eiv) {
    uint32_t v = 0; VkResult r = eiv(&v);
    printf("instanceVersion rc=%d %u.%u.%u\n", r,
           VK_API_VERSION_MAJOR(v), VK_API_VERSION_MINOR(v), VK_API_VERSION_PATCH(v));
  }
  pfn_ci ci = (pfn_ci)gipa(NULL, "vkCreateInstance");
  if (!ci) { printf("MISSING vkCreateInstance\n"); return 1; }
  VkApplicationInfo ai; memset(&ai, 0, sizeof ai);
  ai.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
  ai.pApplicationName = "kbase-vk-probe"; ai.applicationVersion = 1;
  ai.pEngineName = "none"; ai.engineVersion = 1;
  ai.apiVersion = VK_API_VERSION_1_3;
  VkInstanceCreateInfo iki; memset(&iki, 0, sizeof iki);
  iki.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
  iki.pApplicationInfo = &ai;
  VkInstance inst = VK_NULL_HANDLE;
  VkResult r = ci(&iki, NULL, &inst);
  printf("vkCreateInstance rc=%d\n", r);
  if (r != VK_SUCCESS || inst == VK_NULL_HANDLE) return 1;

  PFN_vkEnumeratePhysicalDevices epd =
      (PFN_vkEnumeratePhysicalDevices)gipa(inst, "vkEnumeratePhysicalDevices");
  PFN_vkGetPhysicalDeviceProperties gpp =
      (PFN_vkGetPhysicalDeviceProperties)gipa(inst, "vkGetPhysicalDeviceProperties");
  PFN_vkGetPhysicalDeviceMemoryProperties gmp =
      (PFN_vkGetPhysicalDeviceMemoryProperties)gipa(inst, "vkGetPhysicalDeviceMemoryProperties");
  PFN_vkGetPhysicalDeviceQueueFamilyProperties gqf =
      (PFN_vkGetPhysicalDeviceQueueFamilyProperties)gipa(inst, "vkGetPhysicalDeviceQueueFamilyProperties");
  if (!epd || !gpp || !gmp || !gqf) { printf("MISSING device-level enum\n"); return 1; }
  uint32_t n = 0; r = epd(inst, &n, NULL);
  printf("vkEnumeratePhysicalDevices rc=%d count=%u\n", r, n);
  if (n == 0) return 1;
  VkPhysicalDevice pds[8]; if (n > 8) n = 8;
  r = epd(inst, &n, pds);
  printf("enumerate passed rc=%d\n", r);
  VkPhysicalDevice pd = pds[0];
  VkPhysicalDeviceProperties p; memset(&p, 0, sizeof p); gpp(pd, &p);
  printf("deviceName=%s type=%d api=%u.%u.%u driverVersion=0x%08x vendorId=0x%04x deviceId=0x%04x\n",
         p.deviceName, (int)p.deviceType, VK_API_VERSION_MAJOR(p.apiVersion),
         VK_API_VERSION_MINOR(p.apiVersion), VK_API_VERSION_PATCH(p.apiVersion),
         p.driverVersion, p.vendorID, p.deviceID);
  VkPhysicalDeviceMemoryProperties mp; memset(&mp, 0, sizeof mp); gmp(pd, &mp);
  printf("memoryTypes=%u heaps=%u\n", mp.memoryTypeCount, mp.memoryHeapCount);
  for (uint32_t i = 0; i < mp.memoryHeapCount && i < 8; i++)
    printf("  heap[%u] size=%lluMB flags=0x%x\n", i,
           (unsigned long long)(mp.memoryHeaps[i].size >> 20), mp.memoryHeaps[i].flags);
  uint32_t qn = 0; gqf(pd, &qn, NULL);
  VkQueueFamilyProperties qp[8]; if (qn > 8) qn = 8;
  gqf(pd, &qn, qp);
  printf("queueFamilies=%u flags0=0x%x count0=%u\n", qn, qp[0].queueFlags, qp[0].queueCount);

  PFN_vkCreateDevice cd = (PFN_vkCreateDevice)gipa(inst, "vkCreateDevice");
  if (!cd) { printf("MISSING vkCreateDevice\n"); return 1; }
  float prio = 1.0f;
  VkDeviceQueueCreateInfo qci; memset(&qci, 0, sizeof qci);
  qci.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
  qci.queueFamilyIndex = 0; qci.queueCount = 1; qci.pQueuePriorities = &prio;
  VkDeviceCreateInfo dci; memset(&dci, 0, sizeof dci);
  dci.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
  dci.queueCreateInfoCount = 1; dci.pQueueCreateInfos = &qci;
  VkDevice dev = VK_NULL_HANDLE;
  r = cd(pd, &dci, NULL, &dev);
  printf("vkCreateDevice rc=%d\n", r);
  if (r != VK_SUCCESS) return 1;

  PFN_vkCreateBuffer cb = (PFN_vkCreateBuffer)gipa(inst, "vkCreateBuffer");
  PFN_vkGetBufferMemoryRequirements gbmr =
      (PFN_vkGetBufferMemoryRequirements)gipa(inst, "vkGetBufferMemoryRequirements");
  PFN_vkAllocateMemory am = (PFN_vkAllocateMemory)gipa(inst, "vkAllocateMemory");
  PFN_vkBindBufferMemory bbm = (PFN_vkBindBufferMemory)gipa(inst, "vkBindBufferMemory");
  PFN_vkDestroyDevice dd = (PFN_vkDestroyDevice)gipa(inst, "vkDestroyDevice");
  if (!cb || !gbmr || !am || !bbm) { printf("MISSING memory funcs\n"); return 1; }
  VkBufferCreateInfo bci; memset(&bci, 0, sizeof bci);
  bci.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
  bci.size = 1u << 20;
  bci.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
  bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
  VkBuffer buf = VK_NULL_HANDLE;
  r = cb(dev, &bci, NULL, &buf);
  printf("vkCreateBuffer rc=%d\n", r);
  if (r == VK_SUCCESS) {
    VkMemoryRequirements mr; memset(&mr, 0, sizeof mr); gbmr(dev, buf, &mr);
    printf("buffer req size=%llu align=%llu memTypeBits=0x%x\n",
           (unsigned long long)mr.size, (unsigned long long)mr.alignment, mr.memoryTypeBits);
    VkMemoryAllocateInfo mai; memset(&mai, 0, sizeof mai);
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = mr.size; mai.memoryTypeIndex = 0;
    VkDeviceMemory mem = VK_NULL_HANDLE;
    r = am(dev, &mai, NULL, &mem);
    printf("vkAllocateMemory rc=%d\n", r);
    if (r == VK_SUCCESS) {
      r = bbm(dev, buf, mem, 0);
      printf("vkBindBufferMemory rc=%d\n", r);
    }
  }
  PFN_vkDeviceWaitIdle dwi = (PFN_vkDeviceWaitIdle)gipa(inst, "vkDeviceWaitIdle");
  if (dwi) printf("vkDeviceWaitIdle rc=%d\n", dwi(dev));
  if (dd) dd(dev, NULL);
  printf("VK-PROBE-END\n");
  return 0;
}
