//! T-CONSUMER for the Chrysalis-integrated consumer (operating envelope §3). The example is compiled
//! into this test as a module, so the test runs the example's own code. Its transcript must equal the
//! expected transcript byte for byte.

#[allow(dead_code)]
#[path = "../examples/integrated_consumer.rs"]
mod integrated;

#[test]
fn the_integrated_transcript_equals_the_expected_transcript() {
    assert_eq!(
        integrated::run(),
        include_str!("transcripts/integrated_consumer.transcript")
    );
}
