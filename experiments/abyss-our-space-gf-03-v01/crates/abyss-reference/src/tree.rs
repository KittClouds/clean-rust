use std::collections::HashSet;

const MAX_TREE_NODES: usize = 1_000_000;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TreeEdge {
    pub parent: usize,
    pub child: usize,
    pub weight: f64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TreeError {
    TooManyNodes,
    EndpointOutOfRange,
    SelfParent,
    MultipleParents(usize),
    Cycle,
    InvalidWeight,
    PathLengthOverflow,
}

#[derive(Clone, Debug, PartialEq)]
pub struct RootedForest {
    parent: Vec<Option<usize>>,
    parent_edge_weight: Vec<f64>,
    roots: Vec<usize>,
}

impl RootedForest {
    /// Build from explicit parent-to-child edges. Cross edges are not accepted
    /// as tree structure; callers keep them in their typed graph separately.
    pub fn new(node_count: usize, edges: &[TreeEdge]) -> Result<Self, TreeError> {
        if node_count > MAX_TREE_NODES {
            return Err(TreeError::TooManyNodes);
        }
        let mut parent = vec![None; node_count];
        let mut parent_edge_weight = vec![0.0; node_count];
        for edge in edges {
            if edge.parent >= node_count || edge.child >= node_count {
                return Err(TreeError::EndpointOutOfRange);
            }
            if edge.parent == edge.child {
                return Err(TreeError::SelfParent);
            }
            if !edge.weight.is_finite() || edge.weight < 0.0 {
                return Err(TreeError::InvalidWeight);
            }
            if parent[edge.child].replace(edge.parent).is_some() {
                return Err(TreeError::MultipleParents(edge.child));
            }
            parent_edge_weight[edge.child] = edge.weight;
        }
        let roots: Vec<_> = (0..node_count)
            .filter(|&node| parent[node].is_none())
            .collect();
        let mut finished = vec![false; node_count];
        for start in 0..node_count {
            if finished[start] {
                continue;
            }
            let mut chain = HashSet::new();
            let mut node = start;
            loop {
                if finished[node] {
                    break;
                }
                if !chain.insert(node) {
                    return Err(TreeError::Cycle);
                }
                match parent[node] {
                    Some(next) => node = next,
                    None => break,
                }
            }
            for node in chain {
                finished[node] = true;
            }
        }
        Ok(Self {
            parent,
            parent_edge_weight,
            roots,
        })
    }

    pub fn node_count(&self) -> usize {
        self.parent.len()
    }

    pub fn roots(&self) -> &[usize] {
        &self.roots
    }

    fn check_node(&self, node: usize) -> Result<(), TreeError> {
        if node >= self.parent.len() {
            Err(TreeError::EndpointOutOfRange)
        } else {
            Ok(())
        }
    }

    pub fn is_ancestor(&self, ancestor: usize, descendant: usize) -> Result<bool, TreeError> {
        self.check_node(ancestor)?;
        self.check_node(descendant)?;
        let mut cursor = Some(descendant);
        while let Some(node) = cursor {
            if node == ancestor {
                return Ok(true);
            }
            cursor = self.parent[node];
        }
        Ok(false)
    }

    pub fn lowest_common_ancestor(
        &self,
        left: usize,
        right: usize,
    ) -> Result<Option<usize>, TreeError> {
        self.check_node(left)?;
        self.check_node(right)?;
        let mut left_ancestors = HashSet::new();
        let mut cursor = Some(left);
        while let Some(node) = cursor {
            left_ancestors.insert(node);
            cursor = self.parent[node];
        }
        let mut cursor = Some(right);
        while let Some(node) = cursor {
            if left_ancestors.contains(&node) {
                return Ok(Some(node));
            }
            cursor = self.parent[node];
        }
        Ok(None)
    }

    pub fn weighted_path_length(
        &self,
        left: usize,
        right: usize,
    ) -> Result<Option<f64>, TreeError> {
        let Some(common) = self.lowest_common_ancestor(left, right)? else {
            return Ok(None);
        };
        let mut total = 0.0;
        for mut node in [left, right] {
            while node != common {
                total += self.parent_edge_weight[node];
                if !total.is_finite() {
                    return Err(TreeError::PathLengthOverflow);
                }
                node = self.parent[node].expect("common ancestor exists on this path");
            }
        }
        Ok(Some(total))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn forest() -> RootedForest {
        RootedForest::new(
            7,
            &[
                TreeEdge {
                    parent: 0,
                    child: 1,
                    weight: 2.0,
                },
                TreeEdge {
                    parent: 0,
                    child: 2,
                    weight: 3.0,
                },
                TreeEdge {
                    parent: 1,
                    child: 3,
                    weight: 5.0,
                },
                TreeEdge {
                    parent: 1,
                    child: 4,
                    weight: 7.0,
                },
                TreeEdge {
                    parent: 5,
                    child: 6,
                    weight: 11.0,
                },
            ],
        )
        .unwrap()
    }

    #[test]
    fn ancestry_lca_and_weighted_path_are_exact_on_integer_weights() {
        let tree = forest();
        assert!(tree.is_ancestor(0, 4).unwrap());
        assert!(!tree.is_ancestor(2, 4).unwrap());
        assert_eq!(tree.lowest_common_ancestor(3, 4).unwrap(), Some(1));
        assert_eq!(tree.lowest_common_ancestor(3, 6).unwrap(), None);
        assert_eq!(tree.weighted_path_length(3, 4).unwrap(), Some(12.0));
        assert_eq!(tree.weighted_path_length(0, 4).unwrap(), Some(9.0));
    }

    #[test]
    fn rejects_multiparent_cycles_and_invalid_weights() {
        assert_eq!(
            RootedForest::new(
                3,
                &[
                    TreeEdge {
                        parent: 0,
                        child: 2,
                        weight: 1.0
                    },
                    TreeEdge {
                        parent: 1,
                        child: 2,
                        weight: 1.0
                    },
                ]
            ),
            Err(TreeError::MultipleParents(2))
        );
        assert_eq!(
            RootedForest::new(
                2,
                &[
                    TreeEdge {
                        parent: 0,
                        child: 1,
                        weight: 1.0
                    },
                    TreeEdge {
                        parent: 1,
                        child: 0,
                        weight: 1.0
                    },
                ]
            ),
            Err(TreeError::Cycle)
        );
        assert_eq!(
            RootedForest::new(
                2,
                &[TreeEdge {
                    parent: 0,
                    child: 1,
                    weight: f64::NAN
                }]
            ),
            Err(TreeError::InvalidWeight)
        );
    }

    #[test]
    fn reports_path_sum_overflow_explicitly() {
        let tree = RootedForest::new(
            3,
            &[
                TreeEdge {
                    parent: 0,
                    child: 1,
                    weight: f64::MAX,
                },
                TreeEdge {
                    parent: 1,
                    child: 2,
                    weight: f64::MAX,
                },
            ],
        )
        .unwrap();
        assert_eq!(
            tree.weighted_path_length(0, 2),
            Err(TreeError::PathLengthOverflow)
        );
    }
}
