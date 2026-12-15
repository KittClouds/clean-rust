#[path = "src/fix/frame.rs"]
mod frame;
use frame::FixMessage;
fn main() {
    for (label, value) in [("absent", None), ("number", Some("73")),
                           ("text", Some("bad")), ("space_padded", Some(" 73 "))] {
        let m = FixMessage {
            begin_string: "FIX.4.2".into(),
            fields: value.into_iter().map(|v| (34, v.to_string())).collect(),
            raw: String::new(),
        };
        let result = match m.try_seq() {
            Ok(Some(n)) => format!("Some({n})"),
            Ok(None) => "None".into(),
            Err(e) => format!("Err({:?})", e.kind()),
        };
        println!("{label}|{result}|{:?}", m.seq());
    }
}
