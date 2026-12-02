// Match Python's Unicode str.isspace (including the four information separators).

///|
fn upstream_space(c : Char) -> Bool {
  match c {
    '\u0009'..<='\u000d'
    | '\u001c'..<='\u0020'
    | '\u0085'
    | '\u00a0'
    | '\u1680'
    | '\u2000'..<='\u200a'
    | '\u2028'
    | '\u2029'
    | '\u202f'
    | '\u205f'
    | '\u3000' => true
    _ => false
  }
}

///|
fn clean(text : String) -> String {
  let out = StringBuilder()
  let mut started = false
  let mut gap = false
  for c in @normalization.nfkc(text) {
    if upstream_space(c) {
      gap = started
    } else {
      if gap {
        out.write_char(' ')
        gap = false
      }
      out.write_char(
        match c {
          '‐'
          | '‑'
          | '‒'
          | '–'
          | '—'
          | '―'
          | '−'
          | '－'
          | '~'
          | '～' => '-'
          _ => c
        },
      )
      started = true
    }
  }
  out.to_string()
}

///|
fn quote_of(raw : String) -> String {
  String::from_iter(clean(raw).iter().take(240))
}
