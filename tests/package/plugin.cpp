// plugin.cpp - the test plugin of the package tests, for the Windows side
//
// A stereo gain of 0.5 without an editor. One DLL that is a VST2, a VST3 and a CLAP
// plugin, depending on the entry point that is asked for. Built with MinGW from the
// headers in the source tarball: src/include/vestige (GPL 2 or later),
// subprojects/vst3 (GPL 3) and subprojects/clap (MIT). GPL 3 or later, as yabridge.

#include <windows.h>

#include <atomic>
#include <cstring>

#include <clap/clap.h>
#include <pluginterfaces/base/funknownimpl.h>
#include <pluginterfaces/base/ipluginbase.h>
#include <pluginterfaces/vst/ivstaudioprocessor.h>
#include <pluginterfaces/vst/ivstcomponent.h>
#include "vestige/aeffectx.h"

#define EXPORT extern "C" __declspec(dllexport)

template <typename In, typename Out>
static void gain(In in, Out out, int channels, int samples) {
    for (int c = 0; c < channels; c++)
        for (int s = 0; s < samples; s++) out[c][s] = 0.5f * in[c][s];
}

// --- VST2 ---------------------------------------------------------------------------

static intptr_t VST_CALL_CONV dispatcher(AEffect* effect, int op, int, intptr_t, void* data, float) {
    switch (op) {
        case effClose: delete effect; return 1;
        case effGetEffectName:
        case effGetProductString: strcpy(static_cast<char*>(data), "yabridge package test"); return 1;
        case effGetVstVersion: return 2400;
    }
    return 0;
}
static void VST_CALL_CONV set_parameter(AEffect*, int, float) {}
static float VST_CALL_CONV get_parameter(AEffect*, int) { return 0; }
static void VST_CALL_CONV replacing(AEffect*, float** in, float** out, int samples) { gain(in, out, 2, samples); }

EXPORT AEffect* VSTPluginMain(void*) {
    auto effect = new AEffect{};
    effect->magic = kEffectMagic;
    effect->dispatcher = dispatcher;
    effect->process = effect->processReplacing = replacing;
    effect->setParameter = set_parameter;
    effect->getParameter = get_parameter;
    effect->numInputs = effect->numOutputs = 2;
    effect->flags = effFlagsCanReplacing;
    effect->unkown_float = 1;
    effect->uniqueID = CCONST('Y', 'b', 'P', 'T');
    effect->version = 1;
    return effect;
}

// --- CLAP ---------------------------------------------------------------------------

static const char* const features[] = {CLAP_PLUGIN_FEATURE_AUDIO_EFFECT, nullptr};
static const clap_plugin_descriptor_t descriptor = {
    CLAP_VERSION_INIT, "yabridge.package-test", "yabridge package test", "yabridge", "", "", "", "1", "", features};

static uint32_t ports_count(const clap_plugin_t*, bool) { return 1; }
static bool ports_get(const clap_plugin_t*, uint32_t index, bool, clap_audio_port_info_t* info) {
    *info = {};
    strcpy(info->name, "main");
    info->flags = CLAP_AUDIO_PORT_IS_MAIN;
    info->channel_count = 2;
    info->port_type = CLAP_PORT_STEREO;
    info->in_place_pair = CLAP_INVALID_ID;
    return index == 0;
}
static const clap_plugin_audio_ports_t audio_ports = {ports_count, ports_get};

static const clap_plugin_t clap_template = {
    &descriptor, nullptr,
    [](const clap_plugin_t*) { return true; },
    [](const clap_plugin_t* p) { delete p; },
    [](const clap_plugin_t*, double, uint32_t, uint32_t) { return true; },
    [](const clap_plugin_t*) {},
    [](const clap_plugin_t*) { return true; },
    [](const clap_plugin_t*) {},
    [](const clap_plugin_t*) {},
    [](const clap_plugin_t*, const clap_process_t* p) -> clap_process_status {
        gain(p->audio_inputs[0].data32, p->audio_outputs[0].data32, 2, p->frames_count);
        return CLAP_PROCESS_CONTINUE;
    },
    [](const clap_plugin_t*, const char* id) -> const void* {
        return strcmp(id, CLAP_EXT_AUDIO_PORTS) ? nullptr : &audio_ports;
    },
    [](const clap_plugin_t*) {}};
static const clap_plugin_factory_t clap_factory = {
    [](const clap_plugin_factory_t*) -> uint32_t { return 1; },
    [](const clap_plugin_factory_t*, uint32_t) { return &descriptor; },
    [](const clap_plugin_factory_t*, const clap_host_t*, const char*) -> const clap_plugin_t* {
        return new clap_plugin_t(clap_template);
    }};
EXPORT const clap_plugin_entry_t clap_entry;
const clap_plugin_entry_t clap_entry = {
    CLAP_VERSION_INIT,
    [](const char*) { return true; },
    [] {},
    [](const char* id) -> const void* { return strcmp(id, CLAP_PLUGIN_FACTORY_ID) ? nullptr : &clap_factory; }};

// --- VST3 ---------------------------------------------------------------------------

using namespace Steinberg;
using namespace Steinberg::Vst;

DEF_CLASS_IID(Steinberg::Vst::IComponent)
DEF_CLASS_IID(Steinberg::Vst::IAudioProcessor)

// Hosts tell the classes of two plugins apart by this, so the 32-bit one has its own
static const TUID class_id = INLINE_UID(0x59425054, 0x4B544553, 0x59414252, sizeof(void*));

class Gain : public IComponent, public IAudioProcessor {
    std::atomic<uint32> refs{1};

   public:
    virtual ~Gain() = default;

    tresult PLUGIN_API queryInterface(const TUID iid, void** obj) override {
        QUERY_INTERFACE(iid, obj, FUnknown::iid, IComponent)
        QUERY_INTERFACE(iid, obj, IPluginBase::iid, IComponent)
        QUERY_INTERFACE(iid, obj, IComponent::iid, IComponent)
        QUERY_INTERFACE(iid, obj, IAudioProcessor::iid, IAudioProcessor)
        *obj = nullptr;
        return kNoInterface;
    }
    uint32 PLUGIN_API addRef() override { return ++refs; }
    uint32 PLUGIN_API release() override {
        const uint32 left = --refs;
        if (!left) delete this;
        return left;
    }

    tresult PLUGIN_API initialize(FUnknown*) override { return kResultOk; }
    tresult PLUGIN_API terminate() override { return kResultOk; }

    tresult PLUGIN_API getControllerClassId(TUID) override { return kNotImplemented; }
    tresult PLUGIN_API setIoMode(IoMode) override { return kResultOk; }
    int32 PLUGIN_API getBusCount(MediaType type, BusDirection) override { return type == kAudio; }
    tresult PLUGIN_API getBusInfo(MediaType type, BusDirection dir, int32 index, BusInfo& bus) override {
        if (type != kAudio || index) return kInvalidArgument;
        bus = {};
        bus.mediaType = kAudio;
        bus.direction = dir;
        bus.channelCount = 2;
        bus.busType = kMain;
        bus.flags = BusInfo::kDefaultActive;
        return kResultOk;
    }
    tresult PLUGIN_API getRoutingInfo(RoutingInfo&, RoutingInfo&) override { return kNotImplemented; }
    tresult PLUGIN_API activateBus(MediaType, BusDirection, int32, TBool) override { return kResultOk; }
    tresult PLUGIN_API setActive(TBool) override { return kResultOk; }
    tresult PLUGIN_API setState(IBStream*) override { return kResultOk; }
    tresult PLUGIN_API getState(IBStream*) override { return kResultOk; }

    tresult PLUGIN_API setBusArrangements(SpeakerArrangement*, int32, SpeakerArrangement*, int32) override {
        return kResultOk;
    }
    tresult PLUGIN_API getBusArrangement(BusDirection, int32, SpeakerArrangement& arr) override {
        arr = 3;  // left and right
        return kResultOk;
    }
    tresult PLUGIN_API canProcessSampleSize(int32 size) override { return size == kSample32 ? kResultOk : kResultFalse; }
    uint32 PLUGIN_API getLatencySamples() override { return 0; }
    tresult PLUGIN_API setupProcessing(ProcessSetup&) override { return kResultOk; }
    tresult PLUGIN_API setProcessing(TBool) override { return kResultOk; }
    tresult PLUGIN_API process(ProcessData& data) override {
        if (data.numInputs && data.numOutputs)
            gain(data.inputs[0].channelBuffers32, data.outputs[0].channelBuffers32, 2, data.numSamples);
        return kResultOk;
    }
    uint32 PLUGIN_API getTailSamples() override { return 0; }
};

class Factory : public IPluginFactory {
   public:
    tresult PLUGIN_API queryInterface(const TUID iid, void** obj) override {
        QUERY_INTERFACE(iid, obj, FUnknown::iid, IPluginFactory)
        QUERY_INTERFACE(iid, obj, IPluginFactory::iid, IPluginFactory)
        *obj = nullptr;
        return kNoInterface;
    }
    uint32 PLUGIN_API addRef() override { return 1; }
    uint32 PLUGIN_API release() override { return 1; }
    tresult PLUGIN_API getFactoryInfo(PFactoryInfo* info) override {
        *info = PFactoryInfo("yabridge", "", "", 0);
        return kResultOk;
    }
    int32 PLUGIN_API countClasses() override { return 1; }
    tresult PLUGIN_API getClassInfo(int32, PClassInfo* info) override {
        *info = PClassInfo(class_id, PClassInfo::kManyInstances, kVstAudioEffectClass, "yabridge package test");
        return kResultOk;
    }
    tresult PLUGIN_API createInstance(FIDString cid, FIDString iid, void** obj) override {
        if (memcmp(cid, class_id, sizeof(TUID))) return kInvalidArgument;
        auto gain = new Gain;
        const tresult result = gain->queryInterface(iid, obj);
        gain->release();
        return result;
    }
};

EXPORT IPluginFactory* PLUGIN_API GetPluginFactory() {
    static Factory factory;
    return &factory;
}
EXPORT bool InitDll() { return true; }
EXPORT bool ExitDll() { return true; }
