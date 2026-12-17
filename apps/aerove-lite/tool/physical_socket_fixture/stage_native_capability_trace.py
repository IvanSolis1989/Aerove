"""Stage fixed-token native diagnostics over the exact disposable R15 bridge.

The policy delegates unchanged to jni 0.22.4 ThrowRuntimeExAndDefault. API source
references are https://docs.rs/jni/0.22.4/jni/errors/trait.ErrorPolicy.html and
https://docs.rs/jni/0.22.4/jni/vm/struct.JavaVM.html#method.singleton.
Summary and checked ASCII modes emit one fixed token after the stock policy resolves.
No original exception, JSON, input, handle or address is logged.
"""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess


RELATIVE = Path("apps/aerove-lite/meow-native/src/meow_jni.rs")
PIN = "61db65f095c500e49d9bacbf04926fb880ac585fe1f326043158cf643c8c42d5"
ANCHOR = "static EXECUTOR: OnceLock<Result<tokio::runtime::Runtime, String>> = OnceLock::new();"
TOKEN_REGEX = (r"AEROVE-QA native (?:"
               r"(?:capability|invalid-status)-(?:entry|entry-vm-(?:ready|missing)|closure-enter|"
               r"closure-vm-(?:ready|missing)|return-(?:null|nonnull))|"
               r"capability-(?:json-ready|string-created-(?:null|nonnull)|closure-ok)|"
               r"capability-summary-(?:before-closure|before-json|before-string|string-created)-(?:null|nonnull)|"
               r"capability-ascii-(?:before-closure|before-json|before-preparation|prepared|string-created)-"
               r"(?:null|nonnull)|"
               r"policy-(?:error|panic|internal-jni|internal-panic)|"
               r"pending-(?:none|both|check-only|occurred-only|unstable))")

LOG_HELPER = r'''// Test-only fixed-token observer; original error policy remains authoritative.
#[cfg(target_os = "android")]
#[link(name = "log")]
unsafe extern "C" {
    fn __android_log_write(priority: std::os::raw::c_int, tag: *const std::os::raw::c_char,
        text: *const std::os::raw::c_char) -> std::os::raw::c_int;
}
fn qa_native_trace(token: &'static std::ffi::CStr) {
    #[cfg(target_os = "android")]
    unsafe { let _ = __android_log_write(4, c"MeowNativeQA".as_ptr(), token.as_ptr()); }
    #[cfg(not(target_os = "android"))]
    let _ = token;
}
'''

HELPER = LOG_HELPER + r'''fn qa_native_pending(env: &mut jni::Env<'_>, trace: bool) {
    if trace {
        let before = env.exception_check();
        let occurred = env.exception_occurred().is_some();
        let after = env.exception_check();
        qa_native_trace(match (before, occurred, after) {
            (false, false, false) => c"AEROVE-QA native pending-none",
            (true, true, true) => c"AEROVE-QA native pending-both",
            (true, false, true) => c"AEROVE-QA native pending-check-only",
            (false, true, false) => c"AEROVE-QA native pending-occurred-only",
            _ => c"AEROVE-QA native pending-unstable",
        });
    }
}
struct QaNativeTracePolicy;
impl<T: Default, E: std::error::Error> jni::errors::ErrorPolicy<T, E> for QaNativeTracePolicy {
    type Captures<'unowned_env_local: 'native_method, 'native_method> = bool;
    fn on_error<'unowned_env_local: 'native_method, 'native_method>(
        env: &mut jni::Env<'unowned_env_local>, trace: &mut bool, error: E,
    ) -> jni::errors::Result<T> {
        if *trace { qa_native_trace(c"AEROVE-QA native policy-error"); }
        let result = <ThrowRuntimeExAndDefault as jni::errors::ErrorPolicy<T, E>>::on_error(env, &mut (), error);
        qa_native_pending(env, *trace);
        result
    }
    fn on_panic<'unowned_env_local: 'native_method, 'native_method>(
        env: &mut jni::Env<'unowned_env_local>, trace: &mut bool,
        payload: Box<dyn std::any::Any + Send + 'static>,
    ) -> jni::errors::Result<T> {
        if *trace { qa_native_trace(c"AEROVE-QA native policy-panic"); }
        let result = <ThrowRuntimeExAndDefault as jni::errors::ErrorPolicy<T, E>>::on_panic(env, &mut (), payload);
        qa_native_pending(env, *trace);
        result
    }
    fn on_internal_jni_error<'unowned_env_local: 'native_method, 'native_method>(
        trace: &mut bool, error: jni::errors::Error,
    ) -> T where T: Default {
        if *trace { qa_native_trace(c"AEROVE-QA native policy-internal-jni"); }
        <ThrowRuntimeExAndDefault as jni::errors::ErrorPolicy<T, E>>::on_internal_jni_error(&mut (), error)
    }
    fn on_internal_panic<'unowned_env_local: 'native_method, 'native_method>(
        trace: &mut bool, payload: Box<dyn std::any::Any + Send + 'static>,
    ) -> T where T: Default {
        if *trace { qa_native_trace(c"AEROVE-QA native policy-internal-panic"); }
        <ThrowRuntimeExAndDefault as jni::errors::ErrorPolicy<T, E>>::on_internal_panic(&mut (), payload)
    }
}

'''

STATUS = '''pub extern "system" fn Java_dev_aerove_lite_core_MeowNativeCore_status<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>, handle: i64) -> JString<'local> {
    env.with_env(|env| -> Result<JString<'local>, BridgeError> {
        let session = session(handle)?; let snapshot = session.snapshot();
        let mut status = session.owned_runtime().map(|owner| owner.status()).unwrap_or(crate::owned_runtime::OwnedStatus {
            state: "Starting", error: None, api_address: None, runtime_mode: snapshot.runtime_mode,
            tun_ready: false, user_listeners_ready: false, listening: false, core_ready: false });
        match snapshot.phase {
            Phase::Failed => { status.state = "Failed"; if status.error.is_none() { status.error = snapshot.failure.map(|failure| failure.code.to_owned()); } },
            Phase::Stopped => status.state = "Exited",
            _ if matches!(status.state, "Exited" | "Failed") => { status.state = "Starting"; status.error = None; },
            _ => {},
        }
        Ok(env.new_string(serde_json::to_string(&status).map_err(|_| BridgeError("status encoding failed".into()))?)?)
    }).resolve::<ThrowRuntimeExAndDefault>()
}'''

CAPABILITY = '''pub extern "system" fn Java_dev_aerove_lite_core_MeowNativeCore_capabilities<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>) -> JString<'local> {
    env.with_env(|env| -> Result<JString<'local>, BridgeError> {
        let json = executor()?.block_on(crate::capabilities::json())?;
        Ok(env.new_string(json)?)
    }).resolve::<ThrowRuntimeExAndDefault>()
}'''

TRACED_CAPABILITY = '''pub extern "system" fn Java_dev_aerove_lite_core_MeowNativeCore_capabilities<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>) -> JString<'local> {
    qa_native_trace(c"AEROVE-QA native capability-entry");
    qa_native_trace(if JavaVM::singleton().is_ok() { c"AEROVE-QA native capability-entry-vm-ready" }
        else { c"AEROVE-QA native capability-entry-vm-missing" });
    let result = env.with_env(|env| -> Result<JString<'local>, BridgeError> {
        qa_native_trace(c"AEROVE-QA native capability-closure-enter");
        qa_native_trace(if JavaVM::singleton().is_ok() { c"AEROVE-QA native capability-closure-vm-ready" }
            else { c"AEROVE-QA native capability-closure-vm-missing" });
        let json = executor()?.block_on(crate::capabilities::json())?;
        qa_native_trace(c"AEROVE-QA native capability-json-ready");
        let string = env.new_string(json)?;
        qa_native_trace(if string.is_null() { c"AEROVE-QA native capability-string-created-null" }
            else { c"AEROVE-QA native capability-string-created-nonnull" });
        qa_native_pending(env, true);
        qa_native_trace(c"AEROVE-QA native capability-closure-ok");
        Ok(string)
    }).resolve_with::<QaNativeTracePolicy, _>(|| true);
    qa_native_trace(if result.is_null() { c"AEROVE-QA native capability-return-null" }
        else { c"AEROVE-QA native capability-return-nonnull" });
    result
}'''


SUMMARY_CAPABILITY = '''pub extern "system" fn Java_dev_aerove_lite_core_MeowNativeCore_capabilities<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>) -> JString<'local> {
    enum Stage { BeforeClosure, BeforeJson, BeforeString, StringCreated }

    let mut stage = Stage::BeforeClosure;
    let result = env.with_env(|env| -> Result<JString<'local>, BridgeError> {
        stage = Stage::BeforeJson;
        let json = executor()?.block_on(crate::capabilities::json())?;
        stage = Stage::BeforeString;
        let string = env.new_string(json)?;
        stage = Stage::StringCreated;
        Ok(string)
    }).resolve::<ThrowRuntimeExAndDefault>();
    qa_native_trace(match (stage, result.is_null()) {
        (Stage::BeforeClosure, true) => c"AEROVE-QA native capability-summary-before-closure-null",
        (Stage::BeforeClosure, false) => c"AEROVE-QA native capability-summary-before-closure-nonnull",
        (Stage::BeforeJson, true) => c"AEROVE-QA native capability-summary-before-json-null",
        (Stage::BeforeJson, false) => c"AEROVE-QA native capability-summary-before-json-nonnull",
        (Stage::BeforeString, true) => c"AEROVE-QA native capability-summary-before-string-null",
        (Stage::BeforeString, false) => c"AEROVE-QA native capability-summary-before-string-nonnull",
        (Stage::StringCreated, true) => c"AEROVE-QA native capability-summary-string-created-null",
        (Stage::StringCreated, false) => c"AEROVE-QA native capability-summary-string-created-nonnull",
    });
    result
}'''


CHECKED_ASCII_CAPABILITY = '''pub extern "system" fn Java_dev_aerove_lite_core_MeowNativeCore_capabilities<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>) -> JString<'local> {
    enum Stage { BeforeClosure, BeforeJson, BeforePreparation, Prepared, StringCreated }

    let mut stage = Stage::BeforeClosure;
    let result = env.with_env(|env| -> Result<JString<'local>, BridgeError> {
        stage = Stage::BeforeJson;
        let json = executor()?.block_on(crate::capabilities::json())?;
        stage = Stage::BeforePreparation;
        let invalid = || BridgeError("invalid capability JNI text".into());
        if !json.is_ascii() {
            return Err(invalid());
        }
        let bytes = std::ffi::CString::new(json.as_bytes()).map_err(|_| invalid())?;
        let checked = jni::strings::JNIStr::from_cstr(bytes.as_c_str()).ok_or_else(invalid)?;
        stage = Stage::Prepared;
        let string = JString::from_jni_str(env, checked)?;
        stage = Stage::StringCreated;
        Ok(string)
    }).resolve::<ThrowRuntimeExAndDefault>();
    qa_native_trace(match (stage, result.is_null()) {
        (Stage::BeforeClosure, true) => c"AEROVE-QA native capability-ascii-before-closure-null",
        (Stage::BeforeClosure, false) => c"AEROVE-QA native capability-ascii-before-closure-nonnull",
        (Stage::BeforeJson, true) => c"AEROVE-QA native capability-ascii-before-json-null",
        (Stage::BeforeJson, false) => c"AEROVE-QA native capability-ascii-before-json-nonnull",
        (Stage::BeforePreparation, true) => c"AEROVE-QA native capability-ascii-before-preparation-null",
        (Stage::BeforePreparation, false) => c"AEROVE-QA native capability-ascii-before-preparation-nonnull",
        (Stage::Prepared, true) => c"AEROVE-QA native capability-ascii-prepared-null",
        (Stage::Prepared, false) => c"AEROVE-QA native capability-ascii-prepared-nonnull",
        (Stage::StringCreated, true) => c"AEROVE-QA native capability-ascii-string-created-null",
        (Stage::StringCreated, false) => c"AEROVE-QA native capability-ascii-string-created-nonnull",
    });
    result
}'''


def traced_status():
    body = STATUS.replace("    env.with_env(", '''    let trace = handle == -1;
    if trace {
        qa_native_trace(c"AEROVE-QA native invalid-status-entry");
        qa_native_trace(if JavaVM::singleton().is_ok() { c"AEROVE-QA native invalid-status-entry-vm-ready" }
            else { c"AEROVE-QA native invalid-status-entry-vm-missing" });
    }
    let result = env.with_env(''', 1)
    body = body.replace("        let session = session(handle)?;", '''        if trace {
            qa_native_trace(c"AEROVE-QA native invalid-status-closure-enter");
            qa_native_trace(if JavaVM::singleton().is_ok() { c"AEROVE-QA native invalid-status-closure-vm-ready" }
                else { c"AEROVE-QA native invalid-status-closure-vm-missing" });
        }
        let session = session(handle)?;''', 1)
    return body.replace("    }).resolve::<ThrowRuntimeExAndDefault>()\n}", '''    }).resolve_with::<QaNativeTracePolicy, _>(|| trace);
    if trace {
        qa_native_trace(if result.is_null() { c"AEROVE-QA native invalid-status-return-null" }
            else { c"AEROVE-QA native invalid-status-return-nonnull" });
    }
    result
}''', 1)


def once(source, old, new):
    if source.count(old) != 1:
        raise ValueError("Exact native diagnostic selector differs")
    return source.replace(old, new, 1)


def diagnostic_source(summary_only, checked_ascii):
    if checked_ascii:
        if summary_only:
            raise ValueError("Native summary and checked ASCII modes are mutually exclusive")
        return LOG_HELPER, CHECKED_ASCII_CAPABILITY
    return (LOG_HELPER, SUMMARY_CAPABILITY) if summary_only else (HELPER, TRACED_CAPABILITY)


def transform(raw, *, summary_only=False, checked_ascii=False):
    if hashlib.sha256(raw).hexdigest() != PIN:
        raise ValueError("Exact stock Meow JNI source required")
    source = raw.decode("utf-8")
    helper, capability = diagnostic_source(summary_only, checked_ascii)
    source = once(source, ANCHOR, helper + ANCHOR)
    if not (summary_only or checked_ascii):
        source = once(source, STATUS, traced_status())
    return once(source, CAPABILITY, capability).encode("utf-8")


def verify(raw, *, summary_only=False, checked_ascii=False):
    source = raw.decode("utf-8")
    helper, capability = diagnostic_source(summary_only, checked_ascii)
    source = once(source, helper + ANCHOR, ANCHOR)
    if not (summary_only or checked_ascii):
        source = once(source, traced_status(), STATUS)
    stock = once(source, capability, CAPABILITY).encode("utf-8")
    if transform(stock, summary_only=summary_only, checked_ascii=checked_ascii) != raw:
        raise ValueError("Native staged bytes differ from the fixed diagnostic")


def self_test(repository, *, summary_only=False, checked_ascii=False):
    stock = subprocess.check_output(["git", "show", "HEAD:" + RELATIVE.as_posix()], cwd=repository)
    mode = dict(summary_only=summary_only, checked_ascii=checked_ascii)
    staged = transform(stock, **mode)
    verify(staged, **mode)
    literals = re.findall(rb'c"(AEROVE-QA native [^"]+)"', staged)
    if not literals or any(re.fullmatch(TOKEN_REGEX, token.decode()) is None for token in literals):
        raise ValueError("Unrecognized native log token")
    for invalid in (stock + b"\n", staged, stock.replace(b"let json = executor()", b"let json = changed()", 1)):
        try:
            transform(invalid, **mode)
        except ValueError:
            continue
        raise ValueError("Non-stock native source was accepted")
    if checked_ascii:
        token = b"capability-ascii-prepared-null"
    elif summary_only:
        token = b"capability-summary-string-created-nonnull"
    else:
        token = b"capability-json-ready"
    try:
        verify(staged.replace(token, b"capability-other-token", 1), **mode)
    except ValueError:
        pass
    else:
        raise ValueError("Changed native trace was accepted")
    return hashlib.sha256(staged).hexdigest(), len(set(literals))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repository", type=Path)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--verify", action="store_true")
    modes.add_argument("--self-test", action="store_true")
    variants = parser.add_mutually_exclusive_group()
    variants.add_argument("--summary-only", action="store_true", help="trace only the capability return")
    variants.add_argument("--checked-ascii", action="store_true", help="use the checked ASCII capability JSON route")
    args = parser.parse_args()
    mode = dict(summary_only=args.summary_only, checked_ascii=args.checked_ascii)
    if args.self_test:
        repository = args.repository.resolve(strict=True)
        if args.checked_ascii:
            digest, tokens = self_test(repository, **mode)
            print(f"Native checked ASCII self-check passed; stagedSha256={digest} fixedTokens={tokens}")
        else:
            digest, tokens = self_test(repository)
            print(f"Native trace self-check passed; stagedSha256={digest} fixedTokens={tokens}")
            digest, tokens = self_test(repository, summary_only=True)
            print(f"Native summary self-check passed; stagedSha256={digest} fixedTokens={tokens}")
    else:
        target = args.repository.resolve(strict=True) / RELATIVE
        if target.is_symlink() or not target.is_file():
            parser.error("Regular native bridge source required")
        if args.verify:
            verify(target.read_bytes(), **mode)
            print("Exact test-only native capability trace verified")
        else:
            staged = transform(target.read_bytes(), **mode)
            verify(staged, **mode)
            target.write_bytes(staged)
            print("Staged fixed-token native capability trace; not release acceptance")


if __name__ == "__main__":
    main()
