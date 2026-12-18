import torch
from torch import nn

from dataset import context_size, margin_scale, planes


def convolution(inputs, outputs, size):
    return nn.Sequential(
        nn.Conv2d(inputs, outputs, size, padding=size // 2, bias=False),
        nn.BatchNorm2d(outputs),
    )


class Residual(nn.Module):
    def __init__(self, width):
        super().__init__()
        self.first = convolution(width, width, 3)
        self.second = convolution(width, width, 3)
        nn.init.zeros_(self.second[1].weight)

    def forward(self, x):
        return torch.relu(x + self.second(torch.relu(self.first(x))))


class KadoNet(nn.Module):
    def __init__(self, width=48, blocks=4, ownership=False):
        super().__init__()
        self.stem = convolution(planes, width, 3)
        self.inventory = nn.Sequential(nn.Linear(context_size, 128), nn.ReLU())
        self.broadcast = nn.Linear(128, width)
        self.tower = nn.Sequential(*(Residual(width) for _ in range(blocks)))
        self.spatial = nn.Sequential(convolution(width, 24, 1), nn.ReLU(), nn.Conv2d(24, 3, 1))
        self.summary = nn.Sequential(nn.Linear(128 + width, 128), nn.ReLU())
        self.pieces = nn.Linear(128, 21)
        self.values = nn.Linear(128, 4)
        self.owners = None
        if ownership:
            self.owners = nn.Sequential(convolution(width, 24, 1), nn.ReLU(), nn.Conv2d(24, 5, 1))

    def predictions(self, board, context, *, project=True):
        inventory = self.inventory(context)
        bias = self.broadcast(inventory)[:, :, None, None]
        features = self.tower(torch.relu(self.stem(board) + bias))
        maps = self.spatial(features).flatten(1)
        summary = self.summary(torch.cat((features.mean(dim=(2, 3)), inventory), dim=1))
        margins = self.values(summary)
        ownership = None
        projected = None
        if self.owners is not None:
            ownership = self.owners(features)
            occupied = board[:, :4]
            available = 1 - occupied.sum(dim=1, keepdim=True)
            probabilities = ownership.softmax(dim=1)
            if project:
                projected = torch.cat((probabilities[:, 0], probabilities[:, 4]), dim=1).flatten(1)
            expected = (occupied + probabilities[:, :4] * available).sum(dim=(2, 3))
            margins = margins + (expected - expected.mean(dim=1, keepdim=True)) / margin_scale
        scores = torch.cat((maps, self.pieces(summary), margins), dim=1)
        return scores, ownership, projected

    def forward(self, board, context):
        scores, _, projected = self.predictions(board, context)
        if projected is None:
            return scores
        return torch.cat((scores, projected), dim=1)


def load_model(path):
    checkpoint = torch.load(path, map_location="cpu", weights_only=True)
    model = KadoNet(**checkpoint["architecture"])
    model.load_state_dict(checkpoint["weights"])
    return model.eval()
