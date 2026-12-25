// host.cpp - a native plugin host for the package tests, without a display
//
// Usage: host vst2|vst3|clap <plugin>
//
// Loads the plugin as a DAW does, sends 64 blocks of a stereo ramp through it and
// expects them back at half the level, as plugin.cpp does it. Exit status 0 if that
// is what comes back. Built from the headers in the source tarball, see plugin.cpp.

#include <dlfcn.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <clap/clap.h>
#include <pluginterfaces/base/ipluginbase.h>
#include <pluginterfaces/vst/ivstaudioprocessor.h>
#include <pluginterfaces/vst/ivstcomponent.h>
#include <pluginterfaces/vst/ivsthostapplication.h>
#include "vestige/aeffectx.h"

constexpr int block = 128;
static float left_in[block], right_in[block], left_out[block], right_out[block];
static float *in[] = {left_in, right_in}, *out[] = {left_out, right_out};

#define NEED(what) \
    do { \
        if (!(what)) { fprintf(stderr, "failed: %s\n", #what); exit(1); } \
    } while (0)

static void prepare(int n) {
    for (int s = 0; s < block; s++) {
        left_in[s] = (n * block + s) / 8192.0f;
        right_in[s] = -left_in[s];
        left_out[s] = right_out[s] = 99;
    }
}
static void compare() {
    for (int c = 0; c < 2; c++)
        for (int s = 0; s < block; s++) NEED(out[c][s] == 0.5f * in[c][s]);
}

template <typename T>
static T symbol(void* library, const char* name) {
    auto result = reinterpret_cast<T>(dlsym(library, name));
    if (!result) { fprintf(stderr, "no %s in the plugin\n", name); exit(1); }
    return result;
}

static intptr_t master(AEffect*, int op, int, intptr_t, void*, float) { return op == audioMasterVersion ? 2400 : 0; }

static void vst2(void* library) {
    AEffect* effect = symbol<AEffect* (*)(decltype(&master))>(library, "VSTPluginMain")(master);
    NEED(effect && effect->magic == kEffectMagic && effect->numInputs == 2);
    effect->dispatcher(effect, effOpen, 0, 0, nullptr, 0);
    effect->dispatcher(effect, effSetSampleRate, 0, 0, nullptr, 48000);
    effect->dispatcher(effect, effSetBlockSize, 0, block, nullptr, 0);
    effect->dispatcher(effect, effMainsChanged, 0, 1, nullptr, 0);
    for (int n = 0; n < 64; n++) {
        prepare(n);
        effect->processReplacing(effect, in, out, block);
        compare();
    }
    effect->dispatcher(effect, effMainsChanged, 0, 0, nullptr, 0);
    effect->dispatcher(effect, effClose, 0, 0, nullptr, 0);
}

static void clap(void* library, const char* path) {
    const clap_host_t host = {CLAP_VERSION_INIT, nullptr, "package test", "", "", "1",
                              [](const clap_host_t*, const char*) -> const void* { return nullptr; },
                              [](const clap_host_t*) {}, [](const clap_host_t*) {}, [](const clap_host_t*) {}};
    auto entry = symbol<const clap_plugin_entry_t*>(library, "clap_entry");
    NEED(entry->init(path));
    auto factory = static_cast<const clap_plugin_factory_t*>(entry->get_factory(CLAP_PLUGIN_FACTORY_ID));
    NEED(factory && factory->get_plugin_count(factory) == 1);
    auto plugin = factory->create_plugin(factory, &host, factory->get_plugin_descriptor(factory, 0)->id);
    NEED(plugin && plugin->init(plugin));
    NEED(plugin->activate(plugin, 48000, 1, block) && plugin->start_processing(plugin));
    const clap_input_events_t no_events = {nullptr, [](const clap_input_events_t*) -> uint32_t { return 0; },
                                           [](const clap_input_events_t*, uint32_t) -> const clap_event_header_t* { return nullptr; }};
    const clap_output_events_t events_out = {nullptr, [](const clap_output_events_t*, const clap_event_header_t*) { return true; }};
    for (int n = 0; n < 64; n++) {
        prepare(n);
        const clap_audio_buffer_t input = {in, nullptr, 2, 0, 0};
        clap_audio_buffer_t output = {out, nullptr, 2, 0, 0};
        const clap_process_t process = {n * block, block, nullptr, &input, &output, 1, 1, &no_events, &events_out};
        NEED(plugin->process(plugin, &process) != CLAP_PROCESS_ERROR);
        compare();
    }
    plugin->stop_processing(plugin);
    plugin->deactivate(plugin);
    plugin->destroy(plugin);
    entry->deinit();
}

using namespace Steinberg;
using namespace Steinberg::Vst;

DEF_CLASS_IID(Steinberg::Vst::IComponent)
DEF_CLASS_IID(Steinberg::Vst::IAudioProcessor)
DEF_CLASS_IID(Steinberg::Vst::IHostApplication)

class Application : public IHostApplication {
   public:
    tresult PLUGIN_API queryInterface(const TUID iid, void** obj) override {
        QUERY_INTERFACE(iid, obj, FUnknown::iid, IHostApplication)
        QUERY_INTERFACE(iid, obj, IHostApplication::iid, IHostApplication)
        *obj = nullptr;
        return kNoInterface;
    }
    uint32 PLUGIN_API addRef() override { return 1; }
    uint32 PLUGIN_API release() override { return 1; }
    tresult PLUGIN_API getName(String128 name) override {
        const char* text = "package test";
        for (int i = 0; i <= int(strlen(text)); i++) name[i] = text[i];
        return kResultOk;
    }
    tresult PLUGIN_API createInstance(TUID, TUID, void** obj) override {
        *obj = nullptr;
        return kNotImplemented;
    }
};

static void vst3(void* library) {
    Application application;
    NEED(symbol<bool (*)(void*)>(library, "ModuleEntry")(library));
    IPluginFactory* factory = symbol<IPluginFactory* (*)()>(library, "GetPluginFactory")();
    NEED(factory && factory->countClasses() == 1);
    PClassInfo info;
    NEED(factory->getClassInfo(0, &info) == kResultOk);
    IComponent* component = nullptr;
    IAudioProcessor* processor = nullptr;
    NEED(factory->createInstance(info.cid, IComponent::iid, reinterpret_cast<void**>(&component)) == kResultOk);
    NEED(component->initialize(&application) == kResultOk);
    NEED(component->queryInterface(IAudioProcessor::iid, reinterpret_cast<void**>(&processor)) == kResultOk);
    ProcessSetup setup = {kRealtime, kSample32, block, 48000};
    NEED(processor->setupProcessing(setup) == kResultOk);
    NEED(component->activateBus(kAudio, kInput, 0, true) == kResultOk);
    NEED(component->activateBus(kAudio, kOutput, 0, true) == kResultOk);
    NEED(component->setActive(true) == kResultOk);
    processor->setProcessing(true);
    for (int n = 0; n < 64; n++) {
        prepare(n);
        AudioBusBuffers input, output;
        input.numChannels = output.numChannels = 2;
        input.channelBuffers32 = in;
        output.channelBuffers32 = out;
        ProcessData data;
        data.processMode = kRealtime;
        data.symbolicSampleSize = kSample32;
        data.numSamples = block;
        data.numInputs = data.numOutputs = 1;
        data.inputs = &input;
        data.outputs = &output;
        NEED(processor->process(data) == kResultOk);
        compare();
    }
    processor->setProcessing(false);
    component->setActive(false);
    processor->release();
    component->terminate();
    component->release();
    factory->release();
    symbol<bool (*)()>(library, "ModuleExit")();
}

int main(int argc, char** argv) {
    NEED(argc == 3);
    void* library = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
    if (!library) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    if (!strcmp(argv[1], "vst2")) vst2(library);
    else if (!strcmp(argv[1], "vst3")) vst3(library);
    else if (!strcmp(argv[1], "clap")) clap(library, argv[2]);
    else NEED(!"unknown format");
    puts("64 blocks as expected");
    return 0;
}
