// Windows audio endpoint names (Core Audio), used to fill the CBA device lists
// synchronously at mission preInit, before the Discord client exists. The SDK's
// own device list is matched to these by name when a choice is applied.
#pragma once

#include <string>
#include <vector>

namespace dr {

struct DeviceLists {
    std::vector<std::string> inputs;   // active capture endpoints, friendly names
    std::vector<std::string> outputs;  // active render endpoints, friendly names
};

DeviceLists EnumerateWindowsDevices();

// [["in1","in2"],["out1"]] with SQF string escaping, for parseSimpleArray.
std::string ToSqfArray(const DeviceLists& lists);

// Picks the SDK device whose name best matches the wanted Windows name:
// exact (case-insensitive), then either name containing the other. -1 = none.
int MatchDeviceName(const std::string& wanted, const std::vector<std::string>& candidates);

}  // namespace dr
