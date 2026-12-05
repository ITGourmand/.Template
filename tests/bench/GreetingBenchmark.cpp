#include "MyProject/Greeting.hpp"

#include <chrono>
#include <cstddef>
#include <print>

int main()
{
    constexpr int callCount = 10'000'000;
    std::size_t totalLength = 0;
    const auto start = std::chrono::steady_clock::now();
    for (int call = 0; call < callCount; ++call) {
        totalLength += MyProject::helloWorldMessage().size();
    }
    const std::chrono::duration<double, std::nano> elapsed = std::chrono::steady_clock::now() - start;
    std::println("helloWorldMessage: {:.2f} ns per call ({} characters)", elapsed.count() / callCount, totalLength);
}
