//! A tiny append-only JSON writer. Output only -- the core never parses JSON,
//! which keeps the FFI surface dependency free.

pub struct Json {
    buf: String,
}

impl Json {
    pub fn new() -> Self {
        Json {
            buf: String::with_capacity(512),
        }
    }

    pub fn with_capacity(cap: usize) -> Self {
        Json {
            buf: String::with_capacity(cap),
        }
    }

    pub fn raw(&mut self, s: &str) -> &mut Self {
        self.buf.push_str(s);
        self
    }

    pub fn key(&mut self, k: &str) -> &mut Self {
        self.quote(k);
        self.buf.push(':');
        self
    }

    pub fn string(&mut self, v: &str) -> &mut Self {
        self.quote(v);
        self
    }

    pub fn num(&mut self, v: i64) -> &mut Self {
        self.buf.push_str(&itoa(v));
        self
    }

    pub fn bool(&mut self, v: bool) -> &mut Self {
        self.buf.push_str(if v { "true" } else { "false" });
        self
    }

    pub fn null(&mut self) -> &mut Self {
        self.buf.push_str("null");
        self
    }

    pub fn push(&mut self, s: &str) -> &mut Self {
        self.buf.push_str(s);
        self
    }

    fn quote(&mut self, s: &str) {
        self.buf.push('"');
        for c in s.chars() {
            match c {
                '"' => self.buf.push_str("\\\""),
                '\\' => self.buf.push_str("\\\\"),
                '\n' => self.buf.push_str("\\n"),
                '\r' => self.buf.push_str("\\r"),
                '\t' => self.buf.push_str("\\t"),
                c if (c as u32) < 0x20 => {
                    self.buf.push_str(&format!("\\u{:04x}", c as u32));
                }
                c => self.buf.push(c),
            }
        }
        self.buf.push('"');
    }

    pub fn finish(self) -> String {
        self.buf
    }
}

fn itoa(mut v: i64) -> String {
    if v == 0 {
        return "0".to_string();
    }
    let neg = v < 0;
    let mut digits = [0u8; 20];
    let mut i = digits.len();
    // Work with magnitudes so i64::MIN is safe.
    while v != 0 {
        i -= 1;
        digits[i] = b'0' + (v % 10).unsigned_abs() as u8;
        v /= 10;
    }
    let mut s = String::with_capacity(digits.len() - i + 1);
    if neg {
        s.push('-');
    }
    for &b in &digits[i..] {
        s.push(b as char);
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn escapes() {
        let mut j = Json::new();
        j.key("t").string("a\"b\\c\nd");
        assert_eq!(j.finish(), r#""t":"a\"b\\c\nd""#);
    }

    #[test]
    fn numbers() {
        assert_eq!(itoa(0), "0");
        assert_eq!(itoa(-1), "-1");
        assert_eq!(itoa(20791), "20791");
        assert_eq!(itoa(i64::MIN), "-9223372036854775808");
        assert_eq!(itoa(i64::MAX), "9223372036854775807");
    }
}
