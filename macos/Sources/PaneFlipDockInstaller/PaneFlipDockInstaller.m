// Loads the payload into the Dock. It is arm64e, as the Dock is, and needs the debugger entitlement (and the system's protection off).
// It takes no arguments and finds the payload beside itself, so nothing can point it at another file or another app.
#include <Cocoa/Cocoa.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

#include <ptrauth.h>
#if !defined(__arm64__) || !__has_feature(ptrauth_calls)
#error "Build the Dock loader with -arch arm64e, not arm64"
#endif

static kern_return_t (*convertThreadState)(thread_act_t, int, thread_state_flavor_t,
                                           thread_state_t, mach_msg_type_number_t,
                                           thread_state_t, mach_msg_type_number_t *);

// The payload's path is fixed by where this tool stands, never by a caller: the literal slot below is patched with it. The room after the
// code is 512 bytes; a longer path is refused.
#define PAYLOAD_PATH_CAPACITY 512

// A Mach thread is not a normal pthread: the injected stub creates a pthread, which calls dlopen(path). The bootstrap thread then spins with a
// sentinel in x0, so the loader can stop it without interrupting dlopen. This is arm64e machine code; keep the instruction bytes and the
// literal offsets in sync.
static char shell_code[] =
    "\xFF\xC3\x00\xD1"                 // sub        sp, sp, #0x30
    "\xFD\x7B\x02\xA9"                 // stp        x29, x30, [sp, #0x20]
    "\xFD\x83\x00\x91"                 // add        x29, sp, #0x20
    "\xA0\xC3\x1F\xB8"                 // stur       w0, [x29, #-0x4]
    "\xE1\x0B\x00\xF9"                 // str        x1, [sp, #0x10]
    "\xE0\x23\x00\x91"                 // add        x0, sp, #0x8
    "\x08\x00\x80\xD2"                 // mov        x8, #0
    "\xE8\x07\x00\xF9"                 // str        x8, [sp, #0x8]
    "\xE1\x03\x08\xAA"                 // mov        x1, x8
    "\xE2\x01\x00\x10"                 // adr        x2, #0x3C
    "\xE2\x23\xC1\xDA"                 // paciza     x2
    "\xE3\x03\x08\xAA"                 // mov        x3, x8
    "\x49\x01\x00\x10"                 // adr        x9, #0x28 ; pthread_create_from_mach_thread
    "\x29\x01\x40\xF9"                 // ldr        x9, [x9]
    "\x20\x01\x3F\xD6"                 // blr        x9
    "\xA0\x4C\x8C\xD2"                 // movz       x0, #0x6265
    "\x20\x2C\xAF\xF2"                 // movk       x0, #0x7961, lsl #16
    "\x09\x00\x00\x10"                 // adr        x9, #0
    "\x20\x01\x1F\xD6"                 // br         x9
    "\xFD\x7B\x42\xA9"                 // ldp        x29, x30, [sp, #0x20]
    "\xFF\xC3\x00\x91"                 // add        sp, sp, #0x30
    "\xC0\x03\x5F\xD6"                 // ret
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x7F\x23\x03\xD5"                 // pacibsp
    "\xFF\xC3\x00\xD1"                 // sub        sp, sp, #0x30
    "\xFD\x7B\x02\xA9"                 // stp        x29, x30, [sp, #0x20]
    "\xFD\x83\x00\x91"                 // add        x29, sp, #0x20
    "\xA0\xC3\x1F\xB8"                 // stur       w0, [x29, #-0x4]
    "\xE1\x0B\x00\xF9"                 // str        x1, [sp, #0x10]
    "\x21\x00\x80\xD2"                 // mov        x1, #1
    "\x60\x01\x00\x10"                 // adr        x0, #0x2c ; payload_path
    "\x09\x01\x00\x10"                 // adr        x9, #0x20 ; dlopen
    "\x29\x01\x40\xF9"                 // ldr        x9, [x9]
    "\x20\x01\x3F\xD6"                 // blr        x9
    "\x09\x00\x80\x52"                 // mov        w9, #0
    "\xE0\x03\x09\xAA"                 // mov        x0, x9
    "\xFD\x7B\x42\xA9"                 // ldp        x29, x30, [sp, #0x20]
    "\xFF\xC3\x00\x91"                 // add        sp, sp, #0x30
    "\xFF\x0F\x5F\xD6"                 // retab
    "\x00\x00\x00\x00\x00\x00\x00\x00" // dlopen's address
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
    "\x00\x00\x00\x00\x00\x00\x00\x00" //
;

static pid_t dockPID(void) {
    NSRunningApplication *dock = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
    if (!dock || dock.isTerminated) return 0;
    return dock.processIdentifier;
}

static int payloadPath(char *path) {
    char executable[PATH_MAX] = {0};
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size) != 0) return -1;
    char resolved[PATH_MAX] = {0};
    if (!realpath(executable, resolved)) return -1;
    char *slash = strrchr(resolved, '/');
    if (!slash) return -1;
    const char *name = "PaneFlipDockPayload.dylib";
    if ((size_t)(slash - resolved) + 1 + strlen(name) + 1 > sizeof(resolved)) return -1;
    strcpy(slash + 1, name);
    if (strlen(resolved) >= PAYLOAD_PATH_CAPACITY) return -1;
    struct stat info;
    if (stat(resolved, &info) != 0 || !S_ISREG(info.st_mode)) return -1;
    strcpy(path, resolved);
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    if (argc != 1) {
        fprintf(stderr, "This loader accepts no arguments.\n");
        return 1;
    }
    char path[PAYLOAD_PATH_CAPACITY] = {0};
    if (payloadPath(path) != 0) {
        fprintf(stderr, "could not find the payload next to this tool\n");
        return 1;
    }
    pid_t pid = dockPID();
    if (!pid) {
        fprintf(stderr, "could not locate Dock.app\n");
        return 1;
    }
    mach_port_t task = 0;
    if (task_for_pid(mach_task_self(), pid, &task) != KERN_SUCCESS) {
        fprintf(stderr, "could not retrieve Dock's task port\n");
        return 1;
    }
    mach_vm_address_t stack = 0, code = 0;
    vm_size_t stack_size = 16 * 1024;
    uint64_t stack_contents = 0x00000000CAFEBABE;
    if (mach_vm_allocate(task, &stack, stack_size, VM_FLAGS_ANYWHERE) != KERN_SUCCESS ||
        mach_vm_write(task, stack, (vm_address_t)&stack_contents, sizeof(uint64_t)) != KERN_SUCCESS ||
        vm_protect(task, stack, stack_size, 1, VM_PROT_READ | VM_PROT_WRITE) != KERN_SUCCESS ||
        mach_vm_allocate(task, &code, sizeof(shell_code), VM_FLAGS_ANYWHERE) != KERN_SUCCESS) {
        fprintf(stderr, "could not prepare Dock's memory\n");
        return 1;
    }
    uint64_t pthread_address = (uint64_t)ptrauth_strip(
        dlsym(RTLD_DEFAULT, "pthread_create_from_mach_thread"), ptrauth_key_function_pointer);
    uint64_t dlopen_address = (uint64_t)ptrauth_strip(
        dlsym(RTLD_DEFAULT, "dlopen"), ptrauth_key_function_pointer);
    memcpy(shell_code + 88, &pthread_address, sizeof(uint64_t));
    memcpy(shell_code + 160, &dlopen_address, sizeof(uint64_t));
    memcpy(shell_code + 168, path, strlen(path));
    if (mach_vm_write(task, code, (vm_address_t)shell_code, sizeof(shell_code)) != KERN_SUCCESS ||
        vm_protect(task, code, sizeof(shell_code), 0, VM_PROT_EXECUTE | VM_PROT_READ) != KERN_SUCCESS) {
        fprintf(stderr, "could not copy the loader into Dock\n");
        return 1;
    }
    void *kernel = dlopen("/usr/lib/system/libsystem_kernel.dylib", RTLD_GLOBAL | RTLD_LAZY);
    if (kernel) {
        convertThreadState = dlsym(kernel, "thread_convert_thread_state");
        dlclose(kernel);
    }
    if (!convertThreadState) {
        fprintf(stderr, "could not find thread_convert_thread_state\n");
        return 1;
    }
    arm_thread_state64_t thread_state = {}, machine_state = {};
    thread_state_flavor_t flavor = ARM_THREAD_STATE64;
    mach_msg_type_number_t count = ARM_THREAD_STATE64_COUNT, machine_count = ARM_THREAD_STATE64_COUNT;
    __darwin_arm_thread_state64_set_pc_fptr(
        thread_state, ptrauth_sign_unauthenticated((void *)code, ptrauth_key_asia, 0));
    __darwin_arm_thread_state64_set_sp(thread_state, stack + (stack_size / 2));
    thread_act_t thread = 0;
    if (thread_create(task, &thread) != KERN_SUCCESS) {
        fprintf(stderr, "could not create a thread in Dock\n");
        return 1;
    }
    if (convertThreadState(thread, 2, flavor, (thread_state_t)&thread_state, count,
                           (thread_state_t)&machine_state, &machine_count) != KERN_SUCCESS) {
        fprintf(stderr, "could not convert the thread state\n");
        return 1;
    }
    thread_terminate(thread);
    if (thread_create_running(task, flavor, (thread_state_t)&machine_state, machine_count, &thread) != KERN_SUCCESS) {
        fprintf(stderr, "could not start the thread in Dock\n");
        return 1;
    }
    usleep(10000);
    int result = 1;
    for (int i = 0; i < 100; ++i) {
        if (thread_get_state(thread, flavor, (thread_state_t)&thread_state, &count) != KERN_SUCCESS) break;
        if (thread_state.__x[0] == 0x79616265) { result = 0; break; }
        usleep(20000);
    }
    thread_terminate(thread);
    return result;
}
