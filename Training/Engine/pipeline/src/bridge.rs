use crate::{
    batch::Inference,
    games::{self, Config},
    records::Result,
};
use kado_search::encoder::Features;
use std::{
    ffi::{CStr, c_char},
    panic::catch_unwind,
};

type Callback = extern "C" fn(usize, usize, *const Features, *mut f32) -> i32;

struct Python(Callback);

impl Inference for Python {
    fn predict(&mut self, model: usize, rows: &[Features], result: &mut [f32]) -> Result<()> {
        if (self.0)(model, rows.len(), rows.as_ptr(), result.as_mut_ptr()) != 0 {
            return Err("model evaluation failed".into());
        }
        Ok(())
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn kado_run(
    arguments: *const c_char,
    evaluate: Option<Callback>,
    output: *mut u8,
    size: usize,
) -> i32 {
    if arguments.is_null() || evaluate.is_none() || output.is_null() || size == 0 {
        return -1;
    }
    let args = unsafe { CStr::from_ptr(arguments) };
    let buffer = unsafe { std::slice::from_raw_parts_mut(output, size) };
    let result = catch_unwind(|| -> Result<String> {
        let config: Config = serde_json::from_slice(args.to_bytes())?;
        let stats = games::run(&config, &mut Python(evaluate.unwrap()))?;
        Ok(serde_json::to_string(&stats)?)
    });
    let (code, text) = match result {
        Ok(Ok(stats)) => (0, stats),
        Ok(Err(error)) => (1, error.to_string()),
        Err(_) => (2, String::from("search aborted")),
    };
    if text.len() >= size {
        return -2;
    }
    buffer[..text.len()].copy_from_slice(text.as_bytes());
    buffer[text.len()] = 0;
    code
}
