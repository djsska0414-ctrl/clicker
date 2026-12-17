#pragma once

#include <array>
#include <atomic>
#include <cstddef>
#include <type_traits>

namespace clicker {

// 한 생산자와 한 소비자가 사용한다. 빈 칸 하나로 포화 상태를 구분한다.
template <typename T, std::size_t Capacity>
class SpscQueue {
    static_assert(Capacity > 0 && Capacity + 1 > Capacity);
    static_assert(std::is_trivially_copyable_v<T> && std::is_trivially_copy_assignable_v<T>);
    static_assert(std::atomic<std::size_t>::is_always_lock_free);
    static constexpr std::size_t slots = Capacity + 1;
    std::array<T, slots> data_{};
    alignas(64) std::atomic<std::size_t> write_{0};
    alignas(64) std::atomic<std::size_t> read_{0};

public:
    static constexpr std::size_t capacity() noexcept { return Capacity; }

    bool push(const T& item) noexcept {
        const auto index = write_.load(std::memory_order_relaxed);
        const auto next = (index + 1) % slots;
        if (next == read_.load(std::memory_order_acquire)) return false;
        data_[index] = item;
        write_.store(next, std::memory_order_release);
        return true;
    }

    bool pop(T& item) noexcept {
        const auto index = read_.load(std::memory_order_relaxed);
        if (index == write_.load(std::memory_order_acquire)) return false;
        item = data_[index];
        read_.store((index + 1) % slots, std::memory_order_release);
        return true;
    }

    // 스트림이 완전히 정지한 동안에만 호출한다.
    void reset() noexcept {
        read_.store(0, std::memory_order_relaxed);
        write_.store(0, std::memory_order_relaxed);
    }
};

}
