//! T-CONSUMER for the standalone kernel consumer (operating envelope §3). The example is compiled into
//! this test as a module, so the test runs the example's own code, not a copy of it. Its transcript
//! must equal the expected transcript byte for byte.

#[allow(dead_code)]
#[path = "../examples/standalone_consumer.rs"]
mod standalone;

#[test]
fn the_standalone_transcript_equals_the_expected_transcript() {
    assert_eq!(
        standalone::run(),
        include_str!("transcripts/standalone_consumer.transcript")
    );
}
