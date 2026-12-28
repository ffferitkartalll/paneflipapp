#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach/mach_vm.h>
#import <mach-o/getsect.h>
#import <ptrauth.h>
#import "DockImage.h"

/// Points every use the Dock makes of an imported function to `replacement`, with the function in `original` first: another thread may call it at once. NO when the Dock does not use it.
static inline BOOL DockRebind(const char *name, void *replacement, void **original) {
    void *function = dlsym(RTLD_DEFAULT, name);
    unsigned long size = 0;
    uintptr_t *slots = (uintptr_t *)getsectiondata((const struct mach_header_64 *)DockHeader(), "__DATA_CONST", "__auth_got", &size);
    if (!function || !slots) return NO;
    *original = function;
    static const uintptr_t addressBits = 0x7fffffffff;   // without the signature
    uintptr_t wanted = (uintptr_t)ptrauth_strip(function, ptrauth_key_function_pointer) & addressBits;
    mach_vm_address_t page = (uintptr_t)slots & ~(uintptr_t)(vm_page_size - 1);
    mach_vm_size_t length = (uintptr_t)slots + size - page;
    if (mach_vm_protect(mach_task_self(), page, length, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) return NO;
    BOOL found = NO;
    for (size_t i = 0; i < size / sizeof(*slots); i++) {
        if ((slots[i] & addressBits) != wanted) continue;
        slots[i] = (uintptr_t)ptrauth_sign_unauthenticated(ptrauth_strip(replacement, ptrauth_key_function_pointer), ptrauth_key_function_pointer, &slots[i]);
        found = YES;
    }
    mach_vm_protect(mach_task_self(), page, length, FALSE, VM_PROT_READ);
    return found;
}
