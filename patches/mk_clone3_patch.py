# -*- coding: utf-8 -*-
import io, os
W = r'E:\exe\k30u-flash\kernel_wrap\fork\patches\clone3-src'
def edit(rel, old, new):
    p = os.path.join(W, rel)
    s = io.open(p, encoding='utf-8', newline='').read()
    n = s.count(old)
    if n != 1:
        raise SystemExit('anchor count %d in %s' % (n, rel))
    io.open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
    print('patched', rel)

edit('include/uapi/linux/sched.h',
     '#define _UAPI_LINUX_SCHED_H\n',
     '#define _UAPI_LINUX_SCHED_H\n\n#include <linux/types.h>\n')

CLONE_ARGS = '''/*
 * clone3() argument structure (Linux 5.3 ABI, backported)
 */
#define CLONE_ARGS_SIZE_VER0 64
#define CLONE_ARGS_SIZE_VER1 80
#define CLONE_ARGS_SIZE_VER2 88

struct clone_args {
\t__aligned_u64 flags;
\t__aligned_u64 pidfd;
\t__aligned_u64 child_tid;
\t__aligned_u64 parent_tid;
\t__aligned_u64 exit_signal;
\t__aligned_u64 stack;
\t__aligned_u64 stack_size;
\t__aligned_u64 tls;
\t__aligned_u64 set_tid;
\t__aligned_u64 set_tid_size;
\t__aligned_u64 cgroup;
};

'''
edit('include/uapi/linux/sched.h',
     '/*\n * Scheduling policies\n */',
     CLONE_ARGS + '/*\n * Scheduling policies\n */')

edit('include/uapi/asm-generic/unistd.h',
     '#define __NR_pidfd_open 434\n__SYSCALL(__NR_pidfd_open, sys_pidfd_open)\n',
     '#define __NR_pidfd_open 434\n__SYSCALL(__NR_pidfd_open, sys_pidfd_open)\n#define __NR_clone3 435\n__SYSCALL(__NR_clone3, sys_clone3)\n')

edit('include/linux/syscalls.h',
     'asmlinkage long sys_fork(void);\n',
     'asmlinkage long sys_fork(void);\nstruct clone_args;\nasmlinkage long sys_clone3(const struct clone_args __user *uargs,\n\t\t\t\tsize_t size);\n')

CLONE3 = '''/*
 * clone3(): backported from Linux 5.3 for Android 17 zygote.
 * 4.14 still has the six-argument _do_fork(), so the clone_args
 * fields are translated back into the legacy parameters here.
 * Fields this kernel cannot honour (pidfd/set_tid/cgroup) are
 * rejected with -EINVAL instead of being silently ignored.
 */
SYSCALL_DEFINE2(clone3, const struct clone_args __user *, uargs, size_t, size)
{
\tstruct clone_args args;
\tunsigned long clone_flags;
\tint __user *parent_tidptr = NULL;
\tint __user *child_tidptr = NULL;

\tif (size < CLONE_ARGS_SIZE_VER0)
\t\treturn -EINVAL;
\tif (size > sizeof(args))
\t\tsize = sizeof(args);

\tmemset(&args, 0, sizeof(args));
\tif (copy_from_user(&args, uargs, size))
\t\treturn -EFAULT;

\t/* clone3 carries the exit signal in a separate field */
\tif (args.exit_signal & ~(u64)CSIGNAL)
\t\treturn -EINVAL;

\tclone_flags = args.flags | (args.exit_signal & CSIGNAL);

\tif (clone_flags & CLONE_PIDFD)
\t\treturn -EINVAL;
\tif (args.pidfd || args.set_tid || args.set_tid_size || args.cgroup)
\t\treturn -EINVAL;

\tif (clone_flags & CLONE_PARENT_SETTID)
\t\tparent_tidptr = (int __user *)args.parent_tid;
\tif (clone_flags & (CLONE_CHILD_SETTID | CLONE_CHILD_CLEARTID))
\t\tchild_tidptr = (int __user *)args.child_tid;

\treturn _do_fork(clone_flags, args.stack, args.stack_size,
\t\t\tparent_tidptr, child_tidptr, args.tls);
}

'''
edit('kernel/fork.c',
     '#ifdef __ARCH_WANT_SYS_FORK\nSYSCALL_DEFINE0(fork)',
     CLONE3 + '#ifdef __ARCH_WANT_SYS_FORK\nSYSCALL_DEFINE0(fork)')
print('OK')