#pragma once
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <ks.h>
#include <ksmedia.h>
#include <deque>
#include <cmath>

// Each endpoint remains on the recorder's COM thread. Only opened on explicit opt-in.
struct Endpoint {
    ComPtr<IAudioClient> client;
    ComPtr<IAudioCaptureClient> input;
    std::deque<float> queue;
    unsigned channels=0,rate=0,bits=0;
    bool fp=false, started=false;
    long long phase=0;
    void open(bool loopback){
        ComPtr<IMMDeviceEnumerator> devices;
        ComPtr<IMMDevice> dev;
        check(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&devices)));
        check(devices->GetDefaultAudioEndpoint(loopback?eRender:eCapture,eConsole,&dev));
        check(dev->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,(void**)client.GetAddressOf()));
        WAVEFORMATEX* fmt=nullptr;
        check(client->GetMixFormat(&fmt));
        std::unique_ptr<WAVEFORMATEX,decltype(&CoTaskMemFree)> cleanup(fmt,CoTaskMemFree);
        channels=fmt->nChannels;rate=fmt->nSamplesPerSec;bits=fmt->wBitsPerSample;
        auto tag=fmt->wFormatTag;
        if(tag==WAVE_FORMAT_EXTENSIBLE)tag=(WORD)reinterpret_cast<WAVEFORMATEXTENSIBLE*>(fmt)->SubFormat.Data1;
        fp=tag==WAVE_FORMAT_IEEE_FLOAT;
        if(!channels || !rate || (fp?bits!=32:(tag!=WAVE_FORMAT_PCM || (bits!=16 && bits!=24 && bits!=32))))throw AUDCLNT_E_UNSUPPORTED_FORMAT;
        check(client->Initialize(AUDCLNT_SHAREMODE_SHARED,loopback?AUDCLNT_STREAMFLAGS_LOOPBACK:0,2000000,0,fmt,nullptr));
        check(client->GetService(IID_PPV_ARGS(&input)));
    }
    void run(bool on){
        if(!client || on==started)return;
        if(on)check(client->Start());
        else{check(client->Stop());check(client->Reset());queue.clear();phase=0;}
        started=on;
    }
    ~Endpoint(){if(started)client->Stop();}
    float value(BYTE* p){
        if(fp){float f;memcpy(&f,p,4);return std::isfinite(f)?f:0;}
        int v=0;memcpy((BYTE*)&v+4-bits/8,p,bits/8);return float(v/2147483648.);
    }
    void drain(){
        if(!started)return;
        UINT32 n=0;
        for(;;){
            check(input->GetNextPacketSize(&n));if(!n)break;
            BYTE* raw=nullptr;DWORD flags=0;
            check(input->GetBuffer(&raw,&n,&flags,nullptr,nullptr));
            for(UINT32 i=0;i<n;i++){
                phase+=48000;
                while(phase>=rate){
                    for(unsigned ch=0;ch<2;ch++){
                        unsigned offset=(i*channels+std::min(ch,channels-1))*(bits/8);
                        queue.push_back((flags&AUDCLNT_BUFFERFLAGS_SILENT)?0.f:value(raw+offset));
                    }
                    phase-=rate;
                }
            }
            check(input->ReleaseBuffer(n));
        }
        while(queue.size()>96000)queue.pop_front();
    }
    float pop(){if(queue.empty())return 0;float x=queue.front();queue.pop_front();return x;}
};

struct Sound {
    Endpoint system,mic;
    int mask=0;
    void open(int flags){
        mask=flags;
        if(mask&1)system.open(true);
        if(mask&2)mic.open(false);
    }
    void run(bool on){system.run(on);mic.run(on);}
    void drain(){system.drain();mic.drain();}
    std::atomic<int>* level=nullptr;
    void mix(short* dest,int count){
        int peak=0;
        for(int k=0;k<count;k++){
            float y=(system.pop()+mic.pop())*(mask==3?0.64f:1.f);
            dest[k]=short(std::clamp(y,-1.f,1.f)*32767.f);
            peak=std::max(peak,std::abs(int(dest[k])));
        }
        if(level && peak>level->load())level->store(peak);
    }
};
struct AudioTrack {
    DWORD id=0;
    LONGLONG samples=0;
    void configure(IMFSinkWriter* writer){
        auto type=[](bool compressed){
            ComPtr<IMFMediaType> t;
            check(MFCreateMediaType(&t));
            check(t->SetGUID(MF_MT_MAJOR_TYPE,MFMediaType_Audio));
            check(t->SetGUID(MF_MT_SUBTYPE,compressed?MFAudioFormat_AAC:MFAudioFormat_PCM));
            check(t->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS,2));
            check(t->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND,48000));
            check(t->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE,16));
            check(t->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,compressed?20000:192000));
            if(!compressed)check(t->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT,4));
            else check(t->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE,0));
            return t;
        };
        auto out=type(true);check(writer->AddStream(out.Get(),&id));
        auto in=type(false);check(writer->SetInputMediaType(id,in.Get(),nullptr));
    }
    void writeTo(IMFSinkWriter* writer,Sound& sound,LONGLONG target){
        sound.drain();
        int n=int(target-samples);std::vector<short> pcm(2*n);
        sound.mix(pcm.data(),2*n);writePcm(writer,pcm.data(),n);
    }
    void writePcm(IMFSinkWriter* writer,const short* pcm,int frames){
        LONGLONG target=samples+frames;
        while(samples<target){
            int n=(int)std::min<LONGLONG>(target-samples,1600);
            ComPtr<IMFMediaBuffer> buf;ComPtr<IMFSample> sample;
            check(MFCreateMemoryBuffer(4*n,&buf));BYTE* dst;
            check(buf->Lock(&dst,nullptr,nullptr));
            memcpy(dst,pcm,n*4);pcm+=n*2;
            check(buf->Unlock());check(buf->SetCurrentLength(4*n));
            check(MFCreateSample(&sample));check(sample->AddBuffer(buf.Get()));
            check(sample->SetSampleTime(samples*10000000/48000));
            check(sample->SetSampleDuration((samples+n)*10000000/48000-samples*10000000/48000));
            check(writer->WriteSample(id,sample.Get()));samples+=n;
        }
    }
};
