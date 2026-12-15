import unittest

import torch

import diagnostic_d02 as d02


class WeighingPropositionTests(unittest.TestCase):
    def test_projection_is_orthonormal_and_bounded(self):
        projection = d02.basis(32, 8, 91)
        self.assertEqual(tuple(projection.shape), (32, 8))
        self.assertTrue(torch.allclose(projection.T @ projection, torch.eye(8, dtype=torch.float64), atol=1e-10))

    def test_ridge_recovers_train_defined_linear_partition(self):
        train = torch.tensor([[-2., 0.], [-1., 0.], [1., 0.], [2., 0.]])
        labels = torch.tensor([[1., 0.], [1., 0.], [0., 1.], [0., 1.]])
        scores = d02.ridge_scores(train, labels, torch.tensor([[-3., 0.], [3., 0.]]))
        self.assertEqual(scores.argmax(-1).tolist(), [0, 1])

    def test_name_anonymization_removes_entity_identity(self):
        row = dict(text='Mira trusts Devon.', source_span=[0, 18], entities=[
            dict(id='a', name='Mira', type='agent'), dict(id='b', name='Devon', type='agent')])
        self.assertEqual(d02.anonymize_clause(row, [0, 18]), '<agent> trusts <agent>')

    def test_four_semantic_counterfactual_graphs_are_typed(self):
        rows, graphs = d02.build_synthetic()
        self.assertEqual(len(rows), 64)
        self.assertEqual([d02.status_label(g) for g in graphs[:4]], [
            'POSITIVE_ASSERTION', 'POSITIVE_ASSERTION', 'NEGATIVE_ASSERTION', 'UNCERTAIN'])
        self.assertEqual(graphs[0]['contents'][0]['arguments']['agent'], 'agent-0-kavi')
        self.assertEqual(graphs[1]['contents'][0]['arguments']['agent'], 'agent-0-neris')
        self.assertEqual(graphs[2]['contents'][0]['arguments'], graphs[0]['contents'][0]['arguments'])
        self.assertEqual(graphs[3]['contents'][0]['arguments']['agent'], 'agent-0-neris')
        self.assertEqual(graphs[3]['contents'][0]['arguments']['recipient'], 'agent-0-kavi')
        for row, graph in zip(rows, graphs):
            d02.validate(row, graph)


if __name__ == '__main__':
    unittest.main()
