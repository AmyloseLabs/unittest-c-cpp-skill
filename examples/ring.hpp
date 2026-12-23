// Fixed-capacity FIFO. SPDX: MIT-0
#pragma once
template <class T, int N> class Ring {
    T data_[N]; int head_, size_;
public:
    Ring() : head_(0), size_(0) {}
    bool push(T v) { if (size_ == N) return false; data_[(head_ + size_++) % N] = v; return true; }
    bool pop(T &v) { if (!size_) return false; v = data_[head_]; head_ = (head_ + 1) % N; --size_; return true; }
    int size() const { return size_; }
};
