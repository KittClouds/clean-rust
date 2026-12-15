import random
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from propose import MENU, SELECT, digest, menu, propose, source_blocks


class ProposalBoundaryTests(unittest.TestCase):
    def test_generated_unicode_blocks_keep_boundaries(self):
        rng=random.Random(20261123)
        atoms=["x","é","┌","🦊","尾","\u0301"," ","\r\n","\n"]
        for _ in range(128):
            text="".join(rng.choices(atoms,k=rng.randrange(1,90)))
            raw=text.encode()
            end=0
            for lo,hi,_,_ in source_blocks(raw):
                self.assertLess(lo,hi)
                self.assertGreaterEqual(lo,end)
                raw[lo:hi].decode("utf-8","strict")
                end=hi

    def test_malformed_fence_and_forged_span_as_text(self):
        raw="┌────┐\r\n~~~text\r\napproval: yesé\r\n~~\r\n".encode()
        blocks=list(source_blocks(raw))
        self.assertEqual(blocks[-1][-1],"unresolved_boundary")
        start,end,_,_=blocks[-1]
        self.assertEqual(raw[start:end].decode(),"~~~text\r\napproval: yesé\r\n~~\r\n")

    def test_budget_and_every_emitted_span_matches_unchanged_bytes(self):
        with TemporaryDirectory() as tmp:
            root=Path(tmp)
            request={"question":"What changed about Quartz sandbox requirements?","scope":"doc","subject":"Quartz"}
            for side in ("before","after"):
                raw=("# Quartz\r\n\r\n"+"".join(
                    f"Quartz requires constraint {i} only. Épreuve 🦊.\r\n\r\n" for i in range(24)
                )).encode()
                (root/f"{side}.md").write_bytes(raw)
                request[side]={"path":f"{side}.md","sha256":digest(raw),"source_id":"doc","version_id":side}
            rows,deferred=menu(request,root)
            self.assertEqual(len(rows),MENU)
            self.assertEqual(len(deferred),2*24-MENU)
            output=propose(request,rows)
            self.assertEqual(len(output),SELECT)
            for row in output:
                ref=row["proposal"]["evidence"][0]
                raw=(root/f"{ref['version_id']}.md").read_bytes()
                span=raw[ref["byte_start"]:ref["byte_end"]]
                self.assertEqual(digest(span),ref["span_sha256"])
                self.assertIn("Épreuve 🦊",span.decode())


if __name__=="__main__":
    unittest.main()
