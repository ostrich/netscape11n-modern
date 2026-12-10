.code32
.global _start
.global uselib_compat
.section .text
_start:
    mov $5, %eax                 # open("/proc/self/exe", O_RDONLY)
    mov $image_path, %ebx
    xor %ecx, %ecx
    int $0x80
    test %eax, %eax
    js failed
    push %eax                    # Keep fd on stack while mmap2 uses registers.

    # Keep code pointers as their original offsets. CS adds CODE_BASE for
    # instruction fetches, while DS and SS keep all syscall pointers flat.
    mov $CODE_BASE, %ebx         # Netscape text, including logical page zero
    mov $0x1b8000, %ecx
    mov $5, %edx                 # PROT_READ | PROT_EXEC
    mov $2, %ebp
    call map_file

    mov $0x10000, %ebx           # Flat alias for text tables and strings
    mov $0x1a8000, %ecx
    mov $1, %edx                 # PROT_READ
    mov $0x12, %ebp              # Skip the first 64 KiB of Netscape text.
    call map_file

    mov $0x1b8000, %ebx          # Netscape initialized data
    mov $0x119000, %ecx
    mov $3, %edx                 # PROT_READ | PROT_WRITE
    mov $APP_DATA_PAGE, %ebp
    call map_file

    mov $0x2d1000, %ebx          # Netscape BSS
    mov $0x3000, %ecx
    call map_bss

    mov $(CODE_BASE + 0x2d4000), %ebx # Executable alias for the bootstrap shims
    mov $0x1000, %ecx
    mov $5, %edx
    mov $1, %ebp
    call map_file

    mov $(CODE_BASE + 0x5ffff000), %ebx # libc4 instruction alias
    mov $0x90000, %ecx
    mov $5, %edx
    mov $LIBC_PAGE, %ebp
    call map_file

    mov $0x5ffff000, %ebx        # libc4 flat text, including its header
    mov $0x90000, %ecx
    mov $1, %edx
    mov $LIBC_PAGE, %ebp
    call map_file

    mov $0x6008f000, %ebx         # libc4 initialized data
    mov $0xb000, %ecx
    mov $3, %edx                 # PROT_READ | PROT_WRITE
    mov $(LIBC_PAGE + 0x90), %ebp
    call map_file

    mov $0x6009a000, %ebx         # libc4 zero-filled BSS
    mov $0x2f000, %ecx
    call map_bss

    mov $(CODE_BASE + 0x62eff000), %ebx # ld.so instruction alias
    mov $0x19000, %ecx
    mov $5, %edx
    mov $LDSO_PAGE, %ebp
    call map_file

    mov $0x62eff000, %ebx         # ld.so's flat load segment, including BSS
    mov $0x19000, %ecx
    mov $3, %edx
    mov $LDSO_PAGE, %ebp
    call map_file

    pop %ebx
    mov $6, %eax                 # close
    int $0x80

    mov $123, %eax               # modify_ldt(0x11, &code_segment, 16)
    mov $0x11, %ebx
    mov $code_segment, %ecx
    mov $16, %edx
    int $0x80
    test %eax, %eax
    jne failed

    pop %eax                     # ELF stack starts with argc, followed by argv[].
    mov %esp, %ecx
    lea 4(%ecx,%eax,4), %edx      # envp starts after argv's terminating NULL.
    push %edx
    push %ecx
    push %eax                    # ZMAGIC expects argc, argv pointer, envp pointer.
    ljmp $0x7, $0                # LDT entry 0, ring 3, guest EIP zero

map_bss:
    mov $3, %edx                 # PROT_READ | PROT_WRITE
    mov $0x100022, %esi          # MAP_PRIVATE | MAP_FIXED_NOREPLACE | MAP_ANONYMOUS
    mov $-1, %edi
    xor %ebp, %ebp
    jmp map
map_file:
    mov $0x100002, %esi          # MAP_PRIVATE | MAP_FIXED_NOREPLACE
    mov 4(%esp), %edi            # fd, below this routine's return address
map:
    mov $192, %eax               # mmap2
    int $0x80
    cmp %ebx, %eax
    jne failed
    ret

failed:
    mov $4, %eax                 # write
    mov $2, %ebx
    mov $message, %ecx
    mov $(message_end - message), %edx
    int $0x80
    mov $1, %eax                 # exit
    mov $126, %ebx
    int $0x80

# The two old uselib callers put their pathname in EBX. Their normal
# error handling expects a raw negative errno, just like int 0x80.
uselib_compat:
    push %esi
    push %edi
    mov %ebx, %esi
    mov $ldso_path, %edi
    mov $11, %ecx                # sizeof("/lib/ld.so")
    cld
    repe cmpsb
    je library_ready

    mov %ebx, %esi
    cmpl $0x7273752f, (%esi)     # "/usr"
    jne compare_libc
    add $4, %esi
compare_libc:
    mov $libc_path, %edi
    mov $15, %ecx                # sizeof("/lib/libc.so.4")
    repe cmpsb
    jne library_missing
library_ready:
    xor %eax, %eax
    jmp uselib_return
library_missing:
    mov $-2, %eax                # -ENOENT
uselib_return:
    pop %edi
    pop %esi
    ret

image_path:
    .asciz "/proc/self/exe"
ldso_path:
    .asciz "/lib/ld.so"
libc_path:
    .asciz "/lib/libc.so.4"
message:
    .ascii "Netscape bootstrap: legacy mapping or x86 LDT setup failed.\n"
message_end:
.align 4
code_segment:
    .long 0                     # LDT entry number
    .long CODE_BASE
    .long 0x7ffff               # 2 GiB limit in 4 KiB pages
    .long 0x55                  # 32-bit readable code, limit in pages, usable
.section .note.GNU-stack,"",@progbits
