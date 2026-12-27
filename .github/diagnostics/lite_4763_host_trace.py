"""GDB observer for the owned emulator. Forward signals after recording the stop."""

import json
import time

import gdb


def record_signal(event):
    if not isinstance(event, gdb.SignalEvent) or event.stop_signal not in {"SIGSEGV", "SIGILL", "SIGBUS", "SIGABRT"}:
        return
    thread = gdb.selected_thread()
    print("AEROVE_HOST_SIGNAL " + json.dumps(dict(signal=event.stop_signal, hostUnixNs=time.time_ns(),
                                                  thread=thread.name, ptid=thread.ptid)), flush=True)
    for command in ("p $_siginfo", "x/i $pc", "bt 32", "info threads", "info sharedlibrary", "info proc mappings"):
        print(f"--- {command} ---", flush=True)
        try:
            gdb.execute(command)
        except gdb.error as error:
            print(error, flush=True)
    gdb.flush()


gdb.execute("set pagination off")
gdb.execute("set print thread-events off")
gdb.execute("handle SIGSEGV SIGILL SIGBUS SIGABRT stop print pass")
gdb.events.stop.connect(record_signal)
print("AEROVE_HOST_TRACE_READY " + json.dumps(dict(pid=gdb.selected_inferior().pid, hostUnixNs=time.time_ns())), flush=True)
while gdb.selected_inferior().threads():
    gdb.execute("continue")
print("AEROVE_HOST_TRACE_EXIT " + json.dumps(dict(hostUnixNs=time.time_ns())), flush=True)
