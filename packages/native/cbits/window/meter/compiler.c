#include <libproc.h>
#include <string.h>
#include <unistd.h>

#include "window/meter/meter.h"

#define PROCESS_LIMIT 4096

pid_t responsibility_get_pid_responsible_for_pid(pid_t);

static bool compiles_for(pid_t owner, pid_t process)
{
    char name[64] = "";
    proc_name(process, name, sizeof(name));
    return !strcmp(name, "MTLCompilerService")
        && responsibility_get_pid_responsible_for_pid(process) == owner;
}

double energy_compiler(void)
{
    static pid_t processes[PROCESS_LIMIT];
    pid_t owner = responsibility_get_pid_responsible_for_pid(getpid());
    int count = proc_listallpids(processes, sizeof(processes));
    double joules = 0;
    for (int i = 0; i < count; i++) {
        if (compiles_for(owner, processes[i])) {
            joules += energy_of(processes[i]);
        }
    }
    return joules;
}
