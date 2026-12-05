"""Frozen feature extraction and three predeclared full-menu score policies."""
import platform
import time
import numpy as np
import torch
import transformers
from common import *
from contrast import choose


class Engine:
    def __init__(self):
        from extract import configure
        configure()
        started = time.perf_counter()
        self.tokenizer, self.encoder, self.info = frozen('extract', BASE).load_model()
        selector = frozen('predict', UB26).Selector
        self.head = selector().to('cuda')
        self.head.load_state_dict(torch.load(OUT / 'MOVING-head.pt', weights_only=True, map_location='cpu')['state'])
        self.head.eval()
        self.head.requires_grad_(False)
        assert sum(parameter.numel() for parameter in self.head.parameters()) == 98434
        assert all(not parameter.requires_grad for parameter in self.encoder.parameters())
        scaler = np.load(OUT / 'SELECTOR-SCALER.npz')
        self.mean, self.std = scaler['mean'], scaler['std']
        self.stop = float(np.float32(self.head.stop_bias.detach().cpu()))
        self.catalog = list(rows(OUT / 'EVAL-CATALOG.jsonl'))
        self.groups = list(rows(OUT / 'EVAL-SOURCE-BATCHES.jsonl'))
        self.lookup = {record['text']: record['feature_id'] for record in self.catalog}
        self.raw = None
        self.load_seconds = time.perf_counter() - started
        self.environment = dict(Python=platform.python_version(), Torch=torch.__version__, CUDA=torch.version.cuda,
            Transformers=transformers.__version__, GPU=torch.cuda.get_device_name(), threads=torch.get_num_threads(),
            TF32=False, precision='FP32', head_rows=64, encoder_revision=REVISION)

    def batch(self, group):
        texts = group['payload']
        encoded = self.tokenizer([record['text'] for record in texts], padding=True, truncation=False,
                                 return_offsets_mapping=True, return_special_tokens_mask=True, return_tensors='pt')
        assert encoded['input_ids'].shape[1] == group['length'] and len(texts) == 4
        offsets = encoded.pop('offset_mapping').numpy()
        special = encoded.pop('special_tokens_mask').numpy().astype(bool)
        valid = encoded['attention_mask'].numpy().astype(bool) & ~special
        with torch.inference_mode():
            hidden = self.encoder(**{name: value.to('cuda') for name, value in encoded.items()}).last_hidden_state.float()
        raw = np.empty((len(texts), 1536), np.float32)
        for index, packet in enumerate(texts):
            fact_start = len('Premise: ')
            fact_end = fact_start + len(packet['fact'])
            question_start = len('Premise: ' + packet['fact'] + '\nQuestion: ')
            question_mask = (offsets[index, :, 1] > question_start) & valid[index]
            evidence_mask = ((offsets[index, :, 1] > fact_start) &
                             (offsets[index, :, 0] < fact_end) & valid[index])
            assert question_mask.any() and evidence_mask.any() and not (question_mask & evidence_mask).any()
            question = hidden[index, torch.as_tensor(question_mask, device='cuda')].mean(0)
            evidence = hidden[index, torch.as_tensor(evidence_mask, device='cuda')].mean(0)
            raw[index] = torch.cat((question, evidence)).cpu().numpy()
        return raw

    def score_ids(self, feature_ids):
        block = np.zeros((64, 1536), np.float32)
        for slot, feature_id in enumerate(feature_ids):
            if feature_id is not None:
                raw = self.raw[feature_id]
                block[slot] = (raw - self.mean) / self.std
        with torch.inference_mode():
            values = self.head(torch.as_tensor(block, device='cuda')).cpu().numpy()[:len(feature_ids)]
        return [None if feature_id is None else float(value)
                for feature_id, value in zip(feature_ids, values)]

    def evaluate_menu(self, menu):
        candidates = menu['candidates']
        base_ids = [candidate['base_feature_id'] for candidate in candidates]
        q_alt_ids = [candidate['q_alternate_feature_id'] for candidate in candidates]
        n_base_ids = [candidate['n_current_feature_id'] for candidate in candidates]
        n_alt_ids = [candidate['n_alternate_feature_id'] for candidate in candidates]
        raw_scores = self.score_ids(base_ids)
        q_alternate_scores = self.score_ids(q_alt_ids)
        n_current_scores = self.score_ids(n_base_ids)
        n_alternate_scores = self.score_ids(n_alt_ids)
        q_contrasts = [None if alt is None else float(score) - alt
                       for score, alt in zip(raw_scores, q_alternate_scores)]
        n_contrasts = [None if current is None else current - alt
                       for current, alt in zip(n_current_scores, n_alternate_scores)]
        raw_values = raw_scores + [self.stop]
        choices = dict(R=int(np.argmax(np.asarray(raw_values, np.float32))),
                       Q=choose(q_contrasts), N=choose(n_contrasts))
        return dict(domain=menu['domain'], case_id=menu['case_id'], family_id=menu['family_id'],
            surface=menu['surface'], condition=menu['condition'], current=menu['current'],
            neutral_goal=menu['neutral_goal'], premise_count=len(candidates),
            feature_ids=base_ids, q_alternate_feature_ids=q_alt_ids,
            n_current_feature_ids=n_base_ids, n_alternate_feature_ids=n_alt_ids,
            scores=raw_values, q_alternate_scores=q_alternate_scores,
            q_contrasts=q_contrasts, n_current_scores=n_current_scores,
            n_alternate_scores=n_alternate_scores, n_contrasts=n_contrasts,
            incidence_eligible=[candidate['incidence_eligible'] for candidate in candidates],
            eligible_count=sum(candidate['incidence_eligible'] for candidate in candidates),
            choices=choices, selected_action=None)
