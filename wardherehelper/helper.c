#include <unistd.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <sys/sysctl.h>

// v1.3.0: "raise" lifts mDNSResponder's jetsam task limit to 1024MB.
// LetMeBlock hardcodes 512MB; the strong Pro++ hosts list resident size is
// ~400MB after the 420k memory cap, and v1.2.0 (510k) hit 512MB and
// mDNSResponder was jetsam-killed in a loop, killing all DNS.
#define MEMORYSTATUS_CMD_SET_PRIORITY_PROPERTIES 2
#define MEMORYSTATUS_CMD_SET_JETSAM_HIGH_WATER_MARK 5
#define MEMORYSTATUS_CMD_SET_JETSAM_TASK_LIMIT 6
#define MEMORYSTATUS_CMD_SET_PROCESS_IS_MANAGED 16
extern int memorystatus_control(uint32_t command, pid_t pid, uint32_t flags, void *buffer, size_t buffersize);
typedef struct { int32_t priority; uint64_t user_data; } wa_priority_props_t;

static pid_t find_mdns_pid(void) {
    int mib[3] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL};
    size_t size = 0;
    if (sysctl(mib, 3, NULL, &size, NULL, 0) != 0 || size == 0) return 0;
    struct kinfo_proc *procs = malloc(size);
    if (!procs) return 0;
    if (sysctl(mib, 3, procs, &size, NULL, 0) != 0) { free(procs); return 0; }
    pid_t found = 0;
    size_t count = size / sizeof(struct kinfo_proc);
    for (size_t i = 0; i < count; i++) {
        if (strcmp(procs[i].kp_proc.p_comm, "mDNSResponder") == 0) {
            found = procs[i].kp_proc.p_pid;
            break;
        }
    }
    free(procs);
    return found;
}

static int raise_jetsam(void) {
    // Loop ~6s: mDNSResponder respawns after killall, raise as soon as seen,
    // and keep raising in case LetMeBlock's helper re-applies its 512MB cap.
    int raised = 0;
    for (int i = 0; i < 30; i++) {
        pid_t pid = find_mdns_pid();
        if (pid > 0) {
            wa_priority_props_t props = {19, 0}; // JETSAM_PRIORITY_CRITICAL
            memorystatus_control(MEMORYSTATUS_CMD_SET_PRIORITY_PROPERTIES, pid, 0, &props, sizeof(props));
            memorystatus_control(MEMORYSTATUS_CMD_SET_JETSAM_HIGH_WATER_MARK, pid, -1, NULL, 0);
            memorystatus_control(MEMORYSTATUS_CMD_SET_PROCESS_IS_MANAGED, pid, 0, NULL, 0);
            if (memorystatus_control(MEMORYSTATUS_CMD_SET_JETSAM_TASK_LIMIT, pid, 1024, NULL, 0) == 0)
                raised = 1;
        }
        usleep(200000);
    }
    return raised ? 0 : 1;
}

static int ok_level(const char *s) {
    return s && (!strcmp(s,"light") || !strcmp(s,"normal") || !strcmp(s,"pro") ||
                 !strcmp(s,"pro++") || !strcmp(s,"ultimate"));
}
int main(int argc, char **argv) {
    if (argc < 2) return 2;
    const char *cmd = argv[1];
    setgid(0);
    setuid(0);
    if (!strcmp(cmd, "raise")) return raise_jetsam();
    int valid = !strcmp(cmd,"on") || !strcmp(cmd,"off") || !strcmp(cmd,"status") ||
                !strcmp(cmd,"update") || (!strcmp(cmd,"level") && argc >= 3 && ok_level(argv[2]));
    if (!valid) return 2;
    setenv("PATH", "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:/usr/sbin:/sbin", 1);
    const char *sh = access("/var/jb/bin/sh", X_OK) == 0 ? "/var/jb/bin/sh" : "/bin/sh";
    char *args[5];
    int i = 0;
    args[i++] = (char *)sh;
    args[i++] = "/var/jb/usr/bin/wardhere-adblock";
    args[i++] = (char *)cmd;
    if (!strcmp(cmd,"level")) args[i++] = argv[2];
    args[i] = 0;
    execv(sh, args);
    return 1;
}
