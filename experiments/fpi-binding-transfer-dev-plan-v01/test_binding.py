import unittest

from analyze import byte_span, classify, eligible_write, token_offsets


class BindingReceipts(unittest.TestCase):
    def test_utf8_source_offsets(self):
        text = "Observation: In Évora , Sensor carries mode safe.\nQuery: ..."
        row = {"prompt_id":"utf8","prompt_text":text,
               "observation_text":"In Évora , Sensor carries mode safe.",
               "obs_char_span":[13,49]}
        offsets = token_offsets(row,["In","Évora","Sensor","carries","mode","safe"])
        lo,hi = byte_span(row,offsets,(1,1))
        self.assertEqual(text.encode("utf8")[lo:hi],"Évora".encode("utf8"))

    def test_shadow_refuses_absent_and_overlapping(self):
        base={"safe_to_write_observed":True,"observed_presence":1,
              "unordered_observation_spans":[[1,2],[4,4]],
              "observed_context":"a","observed_entity":"b",
              "observed_relation":0,"observed_value":1}
        self.assertTrue(eligible_write(base))
        self.assertFalse(eligible_write({**base,"observed_presence":0}))
        self.assertFalse(eligible_write({**base,"unordered_observation_spans":[[1,2],[2,4]]}))
        self.assertFalse(eligible_write({**base,"unordered_observation_spans":[[1,2],[1,2]]}))

    def test_mismatch_subtypes_are_one_correspondence(self):
        row={"observed_presence":1,"slice_kind":"CORE_CF",
             "gold_obs_ctx_span":[1,1],"gold_obs_ent_span":[3,3],
             "role_variant":"MISMATCH_CTX"}
        rec={"unordered_observation_spans":[[1,1],[3,3]],
             "loc_oc_ok":True,"loc_oe_ok":True,"correspondence":"MISMATCH"}
        self.assertEqual(classify(row,rec),"correct")


if __name__=="__main__":
    unittest.main()
