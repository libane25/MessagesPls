#include <unistd.h>
#include <string.h>
#include <stdio.h>
static int ok_level(const char *s) {
    return s && (!strcmp(s,"light") || !strcmp(s,"normal") || !strcmp(s,"pro") ||
                 !strcmp(s,"pro++") || !strcmp(s,"ultimate"));
}
int main(int argc, char **argv) {
    if (argc < 2) return 2;
    const char *cmd = argv[1];
    int valid = !strcmp(cmd,"on") || !strcmp(cmd,"off") || !strcmp(cmd,"status") ||
                !strcmp(cmd,"update") || (!strcmp(cmd,"level") && argc >= 3 && ok_level(argv[2]));
    if (!valid) return 2;
    setgid(0);
    setuid(0);
    char *args[5];
    int i = 0;
    args[i++] = "sh";
    args[i++] = "/var/jb/usr/bin/wardhere-adblock";
    args[i++] = (char *)cmd;
    if (!strcmp(cmd,"level")) args[i++] = argv[2];
    args[i] = 0;
    execv("/bin/sh", args);
    return 1;
}
