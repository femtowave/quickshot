#pragma once
#define NOMINMAX
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <windowsx.h>
#include <shlobj.h>
#include <gdiplus.h>
#include <dwmapi.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>
#include <string>
#include <vector>
#include <thread>
#include <atomic>
#include <chrono>
#include <algorithm>
#include <stdexcept>
#include <filesystem>
using std::wstring;
using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;
inline int width(RECT r) {return r.right-r.left;}
inline int height(RECT r) {return r.bottom-r.top;}
inline void check(HRESULT hr) { if (FAILED(hr)) throw hr; }

#ifdef QUICKSHOT_TEST
static std::atomic<bool> failGrab{false},fullDisk{false};
#endif
struct Surface {
    HDC dc=nullptr;
    HBITMAP bitmap=nullptr;
    HGDIOBJ prev=nullptr;
    BYTE *pixels=nullptr;
    int w=0,h=0;
    Surface()=default;
    Surface(const Surface&)=delete;
    ~Surface(){reset();}
    void reset(){
        if(prev) SelectObject(dc,prev);
        if(bitmap) DeleteObject(bitmap);
        if(dc) DeleteDC(dc);
        prev=nullptr; bitmap=nullptr; dc=nullptr; pixels=nullptr;
    }
    void init(int x,int y){
        reset();
        if(x<=0 || y<=0 || 4LL*x*y>INT_MAX) throw E_INVALIDARG;
        w=x; h=y;
        BITMAPINFO bi={};
        bi.bmiHeader={sizeof(BITMAPINFOHEADER),w,-h,1,32,BI_RGB};
        dc=CreateCompatibleDC(nullptr);
        bitmap=CreateDIBSection(dc,&bi,DIB_RGB_COLORS,(void**)&pixels,nullptr,0);
        if(!dc || !bitmap || !(prev=SelectObject(dc,bitmap))) throw E_OUTOFMEMORY;
    }
    void grab(RECT area,bool cursor){
#ifdef QUICKSHOT_TEST
        if(failGrab)throw E_ACCESSDENIED;
#endif
        HDC screen=GetDC(nullptr);
        if(!screen){auto reason=GetLastError();throw HRESULT_FROM_WIN32(reason?reason:ERROR_ACCESS_DENIED);}
        BOOL ok=screen && BitBlt(dc,0,0,width(area),height(area),screen,area.left,area.top,SRCCOPY|CAPTUREBLT);
        if(screen) ReleaseDC(nullptr,screen);
        if(!ok) throw E_FAIL;
        CURSORINFO ci={sizeof(ci)};
        ICONINFO ii={};
        if(cursor && GetCursorInfo(&ci) && (ci.flags&CURSOR_SHOWING) && GetIconInfo(ci.hCursor,&ii)){
            DrawIconEx(dc,ci.ptScreenPos.x-area.left-ii.xHotspot,ci.ptScreenPos.y-area.top-ii.yHotspot,ci.hCursor,0,0,0,nullptr,DI_NORMAL);
            if(ii.hbmMask) DeleteObject(ii.hbmMask);
            if(ii.hbmColor) DeleteObject(ii.hbmColor);
        }
        GdiFlush();
    }
    void crop(const Surface& src,RECT r){
        init(width(r),height(r));
        if(!BitBlt(dc,0,0,w,h,src.dc,r.left,r.top,SRCCOPY)) throw E_FAIL;
        GdiFlush();
    }
    void save(const wstring& name){
        const CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        Gdiplus::Bitmap b(w,h,w*4,PixelFormat32bppRGB,pixels);
        if(b.Save(name.c_str(),&png,nullptr)!=Gdiplus::Ok) throw E_FAIL;
    }
    bool copy(HWND owner){
        // CF_DIB with a positive height is recognized by older paste targets.
        size_t row=w*4;
        HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,sizeof(BITMAPINFOHEADER)+row*h);
        if(!mem) return false;
        auto header=(BITMAPINFOHEADER*)GlobalLock(mem);
        if(!header){GlobalFree(mem);return false;}
        *header={sizeof(*header),w,h,1,32,BI_RGB};
        for(int i=0;i<h;i++) memcpy((BYTE*)(header+1)+i*row,pixels+(h-i-1)*row,row);
        GlobalUnlock(mem);
        bool opened=false;
        for(int i=0;i<6 && !(opened=OpenClipboard(owner));i++) Sleep(12);
        bool ok=opened && EmptyClipboard() && SetClipboardData(CF_DIB,mem);
        if(opened) CloseClipboard();
        if(!ok) GlobalFree(mem);
        return ok;
    }
};

#include "audio.h"
struct Encoder {
    AudioTrack audio;
    ComPtr<IMFSinkWriter> writer;
    DWORD stream=0,bytes=0;
    static constexpr int fps=30;
    void open(const wstring& file,int w,int h,bool enableAudio=false,bool* unsupported=nullptr){
        if(w<32 || h<32 || w>4096 || h>4096 || 1LL*w*h>4096LL*2160) throw E_INVALIDARG;
        bytes=w*h*4;
        check(MFCreateSinkWriterFromURL(file.c_str(),nullptr,nullptr,&writer));
        auto media=[&](GUID format){
            ComPtr<IMFMediaType> type;
            check(MFCreateMediaType(&type));
            check(type->SetGUID(MF_MT_MAJOR_TYPE,MFMediaType_Video));
            check(type->SetGUID(MF_MT_SUBTYPE,format));
            check(type->SetUINT32(MF_MT_INTERLACE_MODE,MFVideoInterlace_Progressive));
            check(MFSetAttributeSize(type.Get(),MF_MT_FRAME_SIZE,w,h));
            check(MFSetAttributeRatio(type.Get(),MF_MT_FRAME_RATE,fps,1));
            check(MFSetAttributeRatio(type.Get(),MF_MT_PIXEL_ASPECT_RATIO,1,1));
            return type;
        };
        auto out=media(MFVideoFormat_H264);
        check(out->SetUINT32(MF_MT_AVG_BITRATE,std::clamp(w*h*5,1000000,32000000)));
        check(writer->AddStream(out.Get(),&stream));
        auto in=media(MFVideoFormat_RGB32);
        check(in->SetUINT32(MF_MT_DEFAULT_STRIDE,w*4));
        const HRESULT inputHr=writer->SetInputMediaType(stream,in.Get(),nullptr);
        if(unsupported)*unsupported=(inputHr==E_NOTIMPL);
#ifdef QUICKSHOT_TEST
        if(FAILED(inputHr))printf("MP4 video SetInputMediaType failed (0x%08lx)\n",(unsigned long)inputHr);
#endif
        check(inputHr);
        if(enableAudio)audio.configure(writer.Get());
        check(writer->BeginWriting());
    }
    void write(const Surface& frame,LONGLONG t,LONGLONG dt){writePixels(frame.pixels,t,dt);}
    void writePixels(const BYTE* pixels,LONGLONG t,LONGLONG dt){
        ComPtr<IMFMediaBuffer> buffer;
        ComPtr<IMFSample> sample;
        check(MFCreateMemoryBuffer(bytes,&buffer));
        BYTE *ptr;
        check(buffer->Lock(&ptr,nullptr,nullptr));
        memcpy(ptr,pixels,bytes);
        check(buffer->Unlock());
        check(buffer->SetCurrentLength(bytes));
        check(MFCreateSample(&sample));
        check(sample->AddBuffer(buffer.Get()));
        check(sample->SetSampleTime(t));
        check(sample->SetSampleDuration(dt));
        check(writer->WriteSample(stream,sample.Get()));
    }
    void finish(){check(writer->Finalize());writer.Reset();}
};
// The encoder runs on its own MTA thread. Capture starts before the first
// H.264 transform loads. Keep memory bounded under load and use real timestamps.
#include <mutex>
#include <condition_variable>
struct Packet {
    LONGLONG index;
    std::vector<BYTE> pixels;
    std::vector<short> pcm;
};
#ifdef QUICKSHOT_TEST
static DWORD testDelayMs=0;
#endif
struct Pipeline {
    std::mutex lock;
    std::condition_variable cv;
    std::deque<Packet> queue;
    // Reuse the last encoded frame's storage without growing the backlog.
    std::vector<BYTE> spare;
    size_t limit;
    bool finished=false;
    std::atomic<HRESULT> error{S_OK};
    std::atomic<bool>* completed=nullptr;
    std::thread thread;
    Pipeline(const wstring& path,int w,int h,bool audio,bool* unsupported=nullptr,std::atomic<bool>* whole=nullptr):completed(whole){
        limit=std::clamp<size_t>((128ULL*1024*1024)/(4ull*w*h),2,60);
        thread=std::thread([=]{
            auto hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
            bool mf=false;
            try{
                check(hr);check(MFStartup(MF_VERSION));mf=true;
#ifdef QUICKSHOT_TEST
                if(testDelayMs)Sleep(testDelayMs);
#endif
                Encoder enc;enc.open(path,w,h,audio,unsupported);
                for(;;){
                    Packet p;
                    {
                        std::unique_lock<std::mutex> guard(lock);
                        cv.wait(guard,[&]{return !queue.empty() || finished;});
                        if(queue.empty())break;
                        p=std::move(queue.front());queue.pop_front();
                    }
                    enc.writePixels(p.pixels.data(),p.index*10000000/Encoder::fps,10000000/Encoder::fps);
                    if(audio)enc.audio.writePcm(enc.writer.Get(),p.pcm.data(),(int)p.pcm.size()/2);
                    {
                        std::lock_guard<std::mutex> g(lock);
                        if(spare.empty())spare.swap(p.pixels);
                    }
                }
                enc.finish();
                if(completed)*completed=true;
            }catch(HRESULT e){error=e;}
            catch(...){error=E_FAIL;}
            if(mf)MFShutdown();
            if(SUCCEEDED(hr))CoUninitialize();
        });
    }
    bool available(){
        check(error.load());
        std::lock_guard<std::mutex> g(lock);return queue.size()<limit;
    }
    void reuse(Packet& p){
        std::lock_guard<std::mutex> g(lock);
        p.pixels.swap(spare);
    }
    void push(Packet&& p){
        {std::lock_guard<std::mutex> g(lock);queue.push_back(std::move(p));}
        cv.notify_one();
    }
    void finish(){
        {std::lock_guard<std::mutex> g(lock);finished=true;}
        cv.notify_one();
        if(thread.joinable())thread.join();
    }
    ~Pipeline(){finish();}
};
// A stalled sink must not shorten the clip when the user presses Stop.
// Drain audio on every tick, including the ticks without a new video frame.
// One reserved packet can extend the final retained image to the last tick.
struct FrameStream {
    Pipeline& pipe;
    Surface& frame;
    Sound& sound;
    LONGLONG next=0,submitted=0;
    std::vector<short> pcm;
    FrameStream(Pipeline& p,Surface& f,Sound& s):pipe(p),frame(f),sound(s){}
    void submit(){
        Packet p;p.index=next-1;pipe.reuse(p);
        p.pixels.assign(frame.pixels,frame.pixels+frame.w*frame.h*4);
        p.pcm.swap(pcm);pipe.push(std::move(p));submitted=next;
    }
    void tick(LONGLONG n,bool captured){
        if(n+1-submitted>Encoder::fps*10)throw HRESULT_FROM_WIN32(ERROR_TIMEOUT);
        if(sound.mask){
            sound.drain();
            auto count=size_t(n+1-next)*2*(48000/Encoder::fps);
            size_t old=pcm.size();pcm.resize(old+count);
            sound.mix(pcm.data()+old,(int)count);
        }
        next=n+1;
        if(captured)submit();
    }
    void finish(){
        if(submitted && next>submitted)submit();
        pipe.finish();check(pipe.error.load());
        if(!submitted)throw E_ABORT;
    }
};
// A coarse Windows sleep can spend a large part of a 33 ms frame period
// waiting past the deadline. Use a private, one-shot timer when supported.
// Deadlines stay tied to the recording clock, including after a missed frame.
struct FrameTimer {
    using Clock=std::chrono::steady_clock;
    static constexpr DWORD highResolution=0x00000002; // CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
    HANDLE timer=CreateWaitableTimerExW(nullptr,nullptr,highResolution,TIMER_MODIFY_STATE|SYNCHRONIZE);
    FrameTimer()=default;
    FrameTimer(const FrameTimer&)=delete;
    FrameTimer& operator=(const FrameTimer&)=delete;
    ~FrameTimer(){if(timer)CloseHandle(timer);}
    void wait(Clock::time_point deadline){
        auto left=deadline-Clock::now();
        if(left<=Clock::duration::zero())return;
        if(timer){
            using Tick=std::chrono::duration<LONGLONG,std::ratio<1,10000000>>;
            LARGE_INTEGER due;
            due.QuadPart=-std::chrono::ceil<Tick>(left).count();
            if(SetWaitableTimer(timer,&due,0,nullptr,nullptr,FALSE) &&
               WaitForSingleObject(timer,INFINITE)==WAIT_OBJECT_0 && Clock::now()>=deadline)return;
        }
        std::this_thread::sleep_until(deadline);
    }
};
constexpr UINT Done=WM_APP+2;
struct Recording {
    std::atomic<bool> stop{false},paused{false},ready{false};
    std::atomic<unsigned> ms{0},dropped{0};
    std::thread worker;
    wstring result;
    bool videoInputUnsupported=false;
    std::atomic<int> level{0},minutes{-1};
    bool clicks=false;
    std::atomic<bool> completed{false},early{false};
    // Leave room to finish the file and for Windows itself.
    static bool almostFull(const wstring& file){
#ifdef QUICKSHOT_TEST
        if(fullDisk)return true;
#endif
        ULARGE_INTEGER left;
        return GetDiskFreeSpaceExW(fs::path(file).parent_path().c_str(),&left,nullptr,nullptr) && left.QuadPart<300000000;
    }
    ~Recording(){join();}
    void join(){stop=true;if(worker.joinable())worker.join();}
    void start(HWND host, RECT area, wstring file,bool cursor,int soundMode=0){
        stop=false;paused=false;ready=false;ms=0;dropped=0;result=file;videoInputUnsupported=false;completed=false;early=false;
        worker=std::thread([=]{
            HRESULT hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
            bool com=SUCCEEDED(hr);
            wstring tmp=file+L".part.mp4";
            bool made=false,wrote=false;
            try{
                check(hr);
                // Sleep would end a long recording. The state ends with this thread.
                SetThreadExecutionState(ES_CONTINUOUS|ES_SYSTEM_REQUIRED|ES_DISPLAY_REQUIRED);
                Surface frame;frame.init((width(area)+1)&~1,(height(area)+1)&~1);
                Sound sound;sound.level=&level;sound.open(soundMode);
                unsigned lastCheck=~0u;
                ULONGLONG ringUntil=0;
                POINT click{};
                bool held=false;
                // The UI reads this flag only after both worker threads have joined.
                Pipeline pipe(tmp,frame.w,frame.h,soundMode!=0,&videoInputUnsupported,&completed);made=true;
                DwmFlush();
                using Clock=std::chrono::steady_clock;
                // The encoder can buffer work. Give the short, time-critical
                // capture thread precedence over that background work.
                SetThreadPriority(GetCurrentThread(),THREAD_PRIORITY_ABOVE_NORMAL);
                FrameTimer timer;
                sound.run(true);
                auto origin=Clock::now();
                FrameStream frames(pipe,frame,sound);
                ready=true;
                while(!stop){
                    if(paused){
                        auto now=Clock::now();sound.run(false);
                        while(paused && !stop){check(pipe.error.load());Sleep(10);}
                        if(stop)break;
                        sound.run(true);origin+=Clock::now()-now;
                    }
                    auto us=std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-origin).count();
                    auto n=std::max(frames.next,us*Encoder::fps/1000000);
                    bool capture=pipe.available();
                    if(capture){
                        frame.grab(area,cursor);
                        if(clicks){
                            bool down=(GetAsyncKeyState(VK_LBUTTON)&0x8000)||(GetAsyncKeyState(VK_RBUTTON)&0x8000);
                            auto now=GetTickCount64();
                            if(down && !held && GetCursorPos(&click) && PtInRect(&area,click))ringUntil=now+350;
                            held=down;
                            if(now<ringUntil){
                                Gdiplus::Graphics graphics(frame.dc);
                                graphics.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
                                Gdiplus::Pen ring(Gdiplus::Color(240,255,175,35),4);
                                int radius=12+int(350-(ringUntil-now))/20;
                                graphics.DrawEllipse(&ring,int(click.x-area.left)-radius,int(click.y-area.top)-radius,2*radius,2*radius);
                            }
                        }
                    }
                    dropped+=unsigned(n-frames.next)+(capture?0u:1u);
                    frames.tick(n,capture);wrote|=capture;
                    if(lastCheck!=unsigned(n/Encoder::fps)){
                        lastCheck=unsigned(n/Encoder::fps);
                        ULARGE_INTEGER freeBytes;
                        if(GetDiskFreeSpaceExW(fs::path(file).parent_path().c_str(),&freeBytes,nullptr,nullptr)){
                            auto rate=std::clamp(frame.w*frame.h*5,1000000,32000000)+(soundMode?192000:0);
                            minutes=int(std::min(99999ULL,(std::max(freeBytes.QuadPart,300000000ULL)-300000000ULL)*8/rate/60));
                        }
                        if(almostFull(file)){early=true;stop=true;}
                    }
                    ms=unsigned(n*1000/Encoder::fps);
                    timer.wait(origin+std::chrono::microseconds((frames.next*1000000+Encoder::fps-1)/Encoder::fps));
                }
                sound.run(false);frames.finish();
                if(!MoveFileW(tmp.c_str(),file.c_str()))throw HRESULT_FROM_WIN32(GetLastError());
            }catch(HRESULT e){hr=e;}
            catch(...){hr=E_FAIL;}
            if(com)CoUninitialize();
            // Capture or sound failed, but the encoder finished what it had.
            if(FAILED(hr) && hr!=E_ABORT && wrote && completed && MoveFileW(tmp.c_str(),file.c_str())){hr=S_OK;early=true;}
            if(FAILED(hr)&&made){
                if(hr==E_ABORT || !wrote)DeleteFileW(tmp.c_str());
                // Preserve non-empty partial files for possible recovery.
                WIN32_FILE_ATTRIBUTE_DATA info={};
                if(GetFileAttributesExW(tmp.c_str(),GetFileExInfoStandard,&info) && !info.nFileSizeHigh && !info.nFileSizeLow)
                    DeleteFileW(tmp.c_str());
            }
            PostMessageW(host,Done,(WPARAM)hr,0);
        });
    }
};
