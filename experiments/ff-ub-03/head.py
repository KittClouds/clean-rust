from torch import nn

class Head(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(2304,64),nn.GELU(),nn.Dropout(.1),nn.Linear(64,3))
    def forward(self,x):return self.net(x)
