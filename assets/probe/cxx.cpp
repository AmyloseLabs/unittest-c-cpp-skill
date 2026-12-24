// C++11, the standard library and exceptions. SPDX: MIT-0
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
int main() {
    std::vector<std::string> v{"a", "b"};
    std::unique_ptr<int> p(new int(2));
    try { throw std::runtime_error("x"); }
    catch (const std::exception &) { return v.size() == static_cast<std::size_t>(*p) ? 0 : 1; }
}
