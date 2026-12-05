#include "MyProject/Greeting.hpp"
#include "tools/Testing.hpp"

TEST_CASE(helloWorldMessageGreetsTheWorld)
{
    Testing::expectEqual(MyProject::helloWorldMessage(), std::string_view("Hello, World!"));
}
