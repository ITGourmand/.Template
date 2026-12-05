#include "MyProject/Greeting.hpp"

#include <emscripten/bind.h>

#include <string>

EMSCRIPTEN_BINDINGS(myproject)
{
    emscripten::function("helloWorldMessage", +[] { return std::string(MyProject::helloWorldMessage()); });
}
