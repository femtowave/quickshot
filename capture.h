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
        HDC screen=GetDC(nullptr);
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
    void open(const wstring& file,int w,int h,bool enableAudio=false){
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
        check(writer->SetInputMediaType(stream,in.Get(),nullptr));
        if(enableAudio)audio.configure(writer.Get());
        check(writer->BeginWriting());
    }
    void write(const Surface& frame,LONGLONG t,LONGLONG dt){
        ComPtr<IMFMediaBuffer> buffer;
        ComPtr<IMFSample> sample;
        check(MFCreateMemoryBuffer(bytes,&buffer));
        BYTE *ptr;
        check(buffer->Lock(&ptr,nullptr,nullptr));
        memcpy(ptr,frame.pixels,bytes);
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
constexpr UINT Done=WM_APP+2;
struct Recording {
    std::atomic<bool> stop{false},paused{false};
    std::atomic<unsigned> ms{0};
    std::thread worker;
    wstring result;
    ~Recording(){join();}
    void join(){stop=true; if(worker.joinable()) worker.join();}
    void start(HWND host, RECT area, wstring file,bool cursor,int soundMode=0){
        stop=false; paused=false; ms=0; result=file;
        worker=std::thread([=]{
            HRESULT hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
            bool com=SUCCEEDED(hr),mf=false;
            wstring tmp=file+L".part.mp4";
            try {
                check(hr);check(MFStartup(MF_VERSION));mf=true;
                Surface frame;
                frame.init((width(area)+1)&~1,(height(area)+1)&~1);
                Sound sound;sound.open(soundMode);
                Encoder enc;enc.open(tmp,frame.w,frame.h,soundMode!=0);
                DwmFlush();
                using Clock=std::chrono::steady_clock;
                sound.run(true);
                auto origin=Clock::now();
                LONGLONG next=0;
                do{
                    if(paused){
                        auto now=Clock::now();
                        sound.run(false);
                        while(paused && !stop) Sleep(12);
                        if(!stop)sound.run(true);
                        origin+=Clock::now()-now;
                        if(stop && next) break;
                    }
                    auto elapsed=std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-origin).count();
                    auto n=std::max(next,elapsed*Encoder::fps/1000000);
                    frame.grab(area,cursor);
                    enc.write(frame,n*10000000/Encoder::fps,10000000/Encoder::fps);
                    if(soundMode)enc.audio.writeTo(enc.writer.Get(),sound,n*48000/Encoder::fps);
                    ms=unsigned(n*1000/Encoder::fps);
                    next=n+1;
                    std::this_thread::sleep_until(origin+std::chrono::microseconds(next*1000000/Encoder::fps));
                }while(!stop);
                if(soundMode)enc.audio.writeTo(enc.writer.Get(),sound,next*48000/Encoder::fps);
                sound.run(false);
                enc.finish();
                if(!MoveFileW(tmp.c_str(),file.c_str())) throw HRESULT_FROM_WIN32(GetLastError());
            }catch(HRESULT e){hr=e;}
            catch(...){hr=E_FAIL;}
            if(mf) MFShutdown();
            if(com) CoUninitialize();
            if(FAILED(hr)) DeleteFileW(tmp.c_str());
            PostMessageW(host,Done,(WPARAM)hr,0);
        });
    }
};
