/* kbase_ver_probe.c — 读取 Mali kbase 内核驱动的 uAPI(UK) 版本。
 *
 * 目的：交叉验证 /sys/module/mali_kbase_mt6991_r49/version 给出的
 *       "r49p1-03bet0 (UK version 1.30)" 是否等于 KBASE_IOCTL_VERSION_CHECK
 *       返回的 major.minor。
 *
 * 事实来源（只取公开 UAPI 定义，未抄代码）：
 *   Arm Mali kbase userspace uAPI（GPL-2.0 WITH Linux-syscall-note）。
 *   - ioctl type = 0x80
 *   - CSF 变体（Valhall 五代起，如 G715/G720/G925）：VERSION_CHECK 为 nr 52
 *   - JM  变体（Midgard/Bifrost）：VERSION_CHECK 为 nr 0
 *   struct kbase_ioctl_version_check { __u16 major; __u16 minor; };
 *   输入为调用方编译时的版本（可为 0），内核回写它实现的版本。
 *   参考：zenithblue-oss/panvk-kbase-android@f9db75de5ee7
 *         patches/kbase-common/files/include/drm-uapi/mali_kbase_ioctl.h
 *
 * 只做 open + ioctl + sysfs 读取，不做任何写入或内存分配。
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define KBASE_IOCTL_TYPE 0x80

struct kbase_ioctl_version_check {
  unsigned short major;
  unsigned short minor;
};

static const char *NODES[] = {"/dev/mali0", "/dev/mali", NULL};

static void first_line(const char *path) {
  int fd = open(path, O_RDONLY);
  char buf[512];
  if (fd < 0) {
    printf("SYSFS %s: OPEN-FAIL errno=%d(%s)\n", path, errno, strerror(errno));
    return;
  }
  ssize_t n = read(fd, buf, sizeof buf - 1);
  close(fd);
  if (n <= 0) {
    printf("SYSFS %s: READ-FAIL errno=%d(%s)\n", path, errno, strerror(errno));
    return;
  }
  buf[n] = 0;
  char *nl = strchr(buf, '\n');
  if (nl) *nl = 0;
  printf("SYSFS %s: %s\n", path, buf);
}

int main(void) {
  printf("PROBE-BEGIN uid=%d euid=%d\n", (int)getuid(), (int)geteuid());

  first_line("/sys/module/mali_kbase_mt6991_r49/version");
  first_line("/sys/class/misc/mali0/device/gpuinfo");
  first_line("/sys/module/mali_kbase_mt6991_r49/srcversion");

  for (int i = 0; NODES[i]; i++) {
    const char *node = NODES[i];
    int fd = open(node, O_RDWR);
    if (fd < 0) {
      printf("NODE %s: OPEN-FAIL errno=%d(%s)\n", node, errno, strerror(errno));
      continue;
    }
    printf("NODE %s: OPEN-OK fd=%d\n", node, fd);

    /* CSF flavour first (nr 52) */
    struct kbase_ioctl_version_check v = {0, 0};
    errno = 0;
    int r = ioctl(fd, _IOWR(KBASE_IOCTL_TYPE, 52, struct kbase_ioctl_version_check), &v);
    printf("IOCTL %s CSF(nr52): rc=%d errno=%d(%s) -> major=%u minor=%u\n",
           node, r, errno, strerror(errno), v.major, v.minor);

    if (r != 0) {
      struct kbase_ioctl_version_check j = {0, 0};
      errno = 0;
      int r2 = ioctl(fd, _IOWR(KBASE_IOCTL_TYPE, 0, struct kbase_ioctl_version_check), &j);
      printf("IOCTL %s JM(nr0): rc=%d errno=%d(%s) -> major=%u minor=%u\n",
             node, r2, errno, strerror(errno), j.major, j.minor);
    }
    close(fd);
  }
  printf("PROBE-END\n");
  return 0;
}