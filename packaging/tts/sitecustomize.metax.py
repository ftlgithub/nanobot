"""Bundle shim for transformers 5.15.x on the Metax/MACA build.

transformers >= 5.15 stores a fresh dynamic cache layer's placeholders as 1-D
empty tensors, so the first `torch.cat([...], dim=-2)` in `update()` raises
`Dimension out of range (expected to be in range of [-1, 0], but got 2)`.
We pre-seed that placeholder with an empty tensor of the same rank as the
incoming states. Static layers are left alone: they preallocate `max_cache_len`.
"""

import transformers.cache_utils as cu

_TARGETS = {"DynamicLayer", "DynamicSlidingWindowLayer"}


def _make_lazy_initialization():
    def lazy_initialization(self, key_states, value_states):
        self.dtype, self.device = key_states.dtype, key_states.device
        self.keys = key_states[:, :, :0, :].clone()
        self.values = value_states[:, :, :0, :].clone()
        self.is_initialized = True

    return lazy_initialization


for _name in dir(cu):
    _cls = getattr(cu, _name)
    if isinstance(_cls, type) and _name in _TARGETS and "lazy_initialization" in _cls.__dict__:
        _cls.lazy_initialization = _make_lazy_initialization()
