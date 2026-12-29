// yabridge: a Wine plugin bridge
// Copyright (C) 2020-2026 Robbert van der Helm
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

#include "common.h"

#include <sys/un.h>

#include <algorithm>
#include <random>
#include <sstream>
#include <string_view>

#include "../utils.h"

namespace fs = ghc::filesystem;

/**
 * Used for generating random identifiers.
 */
constexpr char alphanumeric_characters[] =
    "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

/**
 * The longest socket name we create inside of an endpoint base directory,
 * leaving room for four digit instance IDs.
 */
constexpr std::string_view longest_socket_name =
    "plugin_host_audio_thread_callback_0000.sock";

/**
 * Unix domain socket paths can be at most this long, excluding the null
 * terminator.
 */
constexpr size_t max_socket_path_length = sizeof(sockaddr_un::sun_path) - 1;

ghc::filesystem::path generate_endpoint_base(const std::string& plugin_name) {
    fs::path temp_directory = get_temporary_directory();

    // The plugin name is only a visual indication, so we'll truncate it when it
    // would push the sockets in this directory past the socket path length
    // limit. Otherwise connecting to those sockets fails with `File name too
    // long`, and the plugin will hang while waiting for the Wine host. The cut
    // never splits a UTF-8 sequence, since the path is passed to the Wine host
    // as a command line argument.
    constexpr std::string_view endpoint_base_affixes = "/yabridge--XXXXXXXX/";
    const size_t fixed_length = temp_directory.string().size() +
                                endpoint_base_affixes.size() +
                                longest_socket_name.size();
    size_t name_length = std::min(
        plugin_name.size(), max_socket_path_length -
                                std::min(fixed_length, max_socket_path_length));
    while (name_length > 0 && name_length < plugin_name.size() &&
           (static_cast<unsigned char>(plugin_name[name_length]) & 0xc0) ==
               0x80) {
        name_length--;
    }
    const std::string truncated_plugin_name =
        plugin_name.substr(0, name_length);

    std::random_device random_device;
    std::mt19937 rng(random_device());
    fs::path candidate_endpoint;
    do {
        std::string random_id;
        std::sample(
            alphanumeric_characters,
            alphanumeric_characters + strlen(alphanumeric_characters) - 1,
            std::back_inserter(random_id), 8, rng);

        // We'll get rid of the file descriptors immediately after accepting the
        // sockets, so putting them inside of a subdirectory would only leave
        // behind an empty directory
        std::ostringstream socket_name;
        socket_name << "yabridge-" << truncated_plugin_name << "-"
                    << random_id;

        candidate_endpoint = temp_directory / socket_name.str();
    } while (fs::exists(candidate_endpoint));

    return candidate_endpoint;
}
