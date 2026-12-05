#include "MyProject/Greeting.hpp"

#include <nanobind/nanobind.h>
#include <nanobind/stl/string_view.h>

NB_MODULE(_myproject, module)
{
    module.doc() = "Python bindings of MyProject.";
    module.def("hello_world_message", &MyProject::helloWorldMessage, "The greeting printed by the MyProject program.");
}
