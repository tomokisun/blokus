use std::ops::{BitAnd, BitOr, Sub};

pub const WIDTH: usize = 20;
pub const AREA: usize = WIDTH * WIDTH;
const STRIDE: usize = WIDTH + 1;
const ROW: u64 = (1 << WIDTH) - 1;
const TWO: u64 = ROW | (ROW << STRIDE);
const THREE: u64 = TWO | (ROW << (2 * STRIDE));
const BOARD: Bits = Bits([THREE, THREE, THREE, THREE, THREE, THREE, TWO, 0]);

#[derive(Debug, Clone, Copy, Default, Eq, PartialEq)]
pub struct Bits(pub(crate) [u64; 8]);

impl Bits {
    #[inline(always)]
    pub fn bit(cell: usize) -> Self {
        let mut value = Self::default();
        let row = cell / WIDTH;
        value.0[row / 3] = 1 << ((row % 3) * STRIDE + cell % WIDTH);
        value
    }

    #[inline(always)]
    pub fn contains(self, cell: usize) -> bool {
        let row = cell / WIDTH;
        self.0[row / 3] & (1 << ((row % 3) * STRIDE + cell % WIDTH)) != 0
    }

    #[inline(always)]
    pub fn intersects(self, other: Self) -> bool {
        !(self & other).empty()
    }

    #[inline(always)]
    pub fn empty(self) -> bool {
        self.0.iter().fold(0, |v, word| v | word) == 0
    }

    #[cfg(all(target_arch = "aarch64", target_feature = "neon"))]
    #[inline(always)]
    pub fn count(self) -> u32 {
        use std::arch::aarch64::{uint8x16_t, vaddlvq_u8, vaddq_u8, vcntq_u8};
        unsafe {
            let bytes: [uint8x16_t; 4] = std::mem::transmute(self.0);
            let low = vaddq_u8(vcntq_u8(bytes[0]), vcntq_u8(bytes[1]));
            let high = vaddq_u8(vcntq_u8(bytes[2]), vcntq_u8(bytes[3]));
            u32::from(vaddlvq_u8(vaddq_u8(low, high)))
        }
    }

    #[cfg(not(all(target_arch = "aarch64", target_feature = "neon")))]
    #[inline(always)]
    pub fn count(self) -> u32 {
        self.0.iter().map(|x| x.count_ones()).sum()
    }

    #[inline(always)]
    fn horizontal(self) -> Self {
        Self(self.0.map(|w| (w << 1) | (w >> 1))) & BOARD
    }

    #[inline(always)]
    fn vertical(self) -> Self {
        let word = self.0;
        let mut dst = [0; 8];
        for i in 0..7 {
            let above = if i > 0 { word[i - 1] >> 42 } else { 0 };
            dst[i] = above | (word[i] << 21) | (word[i] >> 21) | (word[i + 1] << 42);
        }
        Self(dst) & BOARD
    }

    #[inline(always)]
    pub fn edges(self) -> Self {
        self.horizontal() | self.vertical()
    }

    #[inline(always)]
    pub fn diagonals(self) -> Self {
        self.vertical().horizontal()
    }

    #[inline(always)]
    pub fn cells(self) -> impl Iterator<Item = usize> {
        self.0.into_iter().enumerate().flat_map(|(i, mut word)| {
            std::iter::from_fn(move || {
                if word == 0 {
                    return None;
                }
                let cell = word.trailing_zeros() as usize;
                word &= word - 1;
                Some(i * 60 + cell - cell / STRIDE)
            })
        })
    }
}

macro_rules! bit_op {
    ($trait:ident, $method:ident, $op:expr) => {
        impl $trait for Bits {
            type Output = Self;
            #[inline(always)]
            fn $method(self, rhs: Self) -> Self {
                Self(std::array::from_fn(|i| $op(self.0[i], rhs.0[i])))
            }
        }
    };
}

bit_op!(BitAnd, bitand, |a, b| a & b);
bit_op!(BitOr, bitor, |a, b| a | b);
bit_op!(Sub, sub, |a, b: u64| a & !b);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dense_populations_do_not_wrap_at_a_byte_boundary() {
        let mut cells = Bits::default();
        for index in 0..AREA {
            cells = cells | Bits::bit(index);
            assert_eq!(cells.count(), index as u32 + 1);
        }
        assert_eq!(cells, BOARD);
        assert_eq!(cells.edges(), BOARD);
        assert_eq!(cells.diagonals(), BOARD);
    }
}
