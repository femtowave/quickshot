#define QUICKSHOT_TEST
#include "main.cpp"
#include <cassert>
void testLanguages(){
    assert(ui::resolve(L"",0x0409)==ui::English);
    for(auto id:{0x0404,0x0c04,0x1404})assert(ui::resolve(L"unknown",id)==ui::Traditional);
    for(auto id:{0x0804,0x1004})assert(ui::resolve(L"",id)==ui::Simplified);
    const wchar_t* expected[]={L"Copy",L"複製",L"复制"};
    for(int i=0;i<ui::Count;i++){
        assert(ui::resolve(ui::tags[i],0x0409)==i);
        assert(applyPreference(300+i,false));
        assert(!wcscmp(ui::snap(),expected[i]));
        mode=Record;assert(!applyPreference(300+(i+1)%ui::Count,false));mode=Ready;
        assert(ui::current==i);
        assert(wcsstr(ui::failed(),L"%08X"));
        for(int k=0;k<4;k++)assert(wcslen(audioName(k))>0);
    }
    assert(!applyPreference(303,false));
    ui::current=ui::English;
    puts("Language selection, fallback and recording lock OK");
}
void testPreferences(){
    for(int i=0;i<4;++i){assert(applyPreference(100+i,false));assert(soundMode==i);}
    mode=Record;assert(!applyPreference(100,false));assert(soundMode==3);mode=Ready;
    assert(applyPreference(100,false));assert(soundMode==0);
    assert(!applyPreference(104,false));
    int first=-1,second=-1;
    for(int i=0;i<5;++i){
        if(first<0 && applyPreference(200+i,false)){first=i;continue;}
        if(first>=0 && RegisterHotKey(nullptr,90,choices[i].mod|MOD_NOREPEAT,choices[i].vk)){second=i;break;}
    }
    if(first>=0 && second>=0){
        assert(!applyPreference(200+second,false));assert(binding==first);
        UnregisterHotKey(nullptr,90);
        assert(applyPreference(200+second,false));assert(binding==second);
        puts("Hotkey conflict and recovery OK");
    }else puts("SKIP hotkey conflict test (busy)");
    if(binding>=0)UnregisterHotKey(nullptr,10+binding);binding=-1;preferred=0;
    puts("Audio preference switch and lock OK");
}
void testSelection(){
    Selection s;s.init(800,600,{0,0});
    s.begin({799,599},6);s.end({0,0});
    assert(width(s.r)==800 && height(s.r)==600);
    s.begin({0,0},6);s.end({60,30});
    assert(s.r.left==60 && s.r.top==30);
    s.begin({200,200},6);s.end({-200,-200});
    assert(s.r.left==0 && s.r.top==0 && width(s.r)==740 && height(s.r)==570);
    s.begin({740,200},6);s.end({760,200});assert(width(s.r)==760);
    s.begin({781,580},6);s.end({781,580});assert(!s.valid());
}
void testToolbarFit(){
    const int centers[]={66,181,293,379,431,483,535,584};
    const int actions[]={1,8,2,4,5,6,7,3};
    for(int w:{640,768,1080,1366,1920,3840}){
        for(float zoom:{1.f,1.25f,1.5f,1.75f,2.f,2.25f,2.5f,3.f}){
            for(int x:{-w,0,1920}){
                RECT m=box(x,120,w,1080);
                for(RECT r:{m,box(x,120,32,32),box(x+w-32,1168,32,32)}){
                    auto layout=layoutToolbar(r,m,zoom);
                    auto t=layout.bounds;
                    assert(t.left>=m.left && t.right<=m.right && t.top>=m.top && t.bottom<=m.bottom);
                    if(w>=638*zoom)assert(layout.zoom==zoom);
                    int y=t.top+layout.pixels(28);
                    for(int i=0;i<8;i++)
                        assert(layout.hit({t.left+layout.pixels(centers[i]),y})==actions[i]);
                    assert(!layout.hit({t.left-1,y}) && !layout.hit({t.right,y}));
                }
            }
        }
    }
    puts("Toolbar fit and button targets OK");
}
void testBadges(){
    int cases=0;
    for(int w:{640,768,800,1080,1366,1920,3840})
    for(int h:{480,640,768,1080,1366,1920})
    for(float zoom:{1.f,1.25f,1.5f,1.75f,2.f,2.25f,2.5f,3.f})
    for(POINT origin: {POINT{0,0},POINT{-w,-h},POINT{1920,144}}){
        int x=origin.x,y=origin.y;
        auto m=box(x,y,w,h);
        for(auto r:{m,box(x,y,320,64),box(x,y,320,170),box(x+w-32,y,32,32),
                    box(x,y+h-32,32,32),box(x+w-32,y+h-32,32,32),
                    box(x+w/2-160,y+h/2-80,320,160),box(x,y+10,w,h-20)}){
            auto bar=layoutToolbar(r,m,zoom);
            assert(bar.zoom==layoutToolbar(m,m,zoom).zoom);
            auto badges=layoutBadges(r,m,m,bar);
            RECT overlap;
            for(auto badge:{badges.audio,badges.size}){
                assert(badge.left>=m.left && badge.right<=m.right && badge.top>=m.top && badge.bottom<=m.bottom);
                assert(!IntersectRect(&overlap,&badge,&bar.bounds));
                if(height(r)<=170)assert(!IntersectRect(&overlap,&badge,&r));
            }
            assert(!IntersectRect(&overlap,&badges.size,&badges.audio));
            ++cases;
        }
    }
    auto screen=box(0,0,1920,1080);
    for(int h=960;h<=980;h++)
        assert(layoutToolbar(box(0,0,1200,h),screen,1.75f).zoom==1.75f);
    printf("Size and audio badges OK (%d layouts)\n",cases);
}
void testUi(){
    desk=box((GetSystemMetrics(SM_CXSCREEN)-860)/2,0,860,520);
    desktop.init(860,520);canvas.init(860,520);
    sel.init(860,520,{249,243});
    {
        Graphics g(desktop.dc);
        LinearGradientBrush bg(Point(0,0),Point(860,520),Color(225,239,255),Color(104,139,190));
        g.FillRectangle(&bg,0,0,860,520);
        for(int i=0;i<6;i++){
            SolidBrush b(Color(160,32+i*18,90+i*16,140+i*15));
            g.FillRectangle(&b,188+i*82,298-(i%3+1)*48,51,(i%3+1)*48);
        }
    }
    paintSelection();GdiFlush();canvas.save(L"idle.png");
    sel.begin({99,66},6);sel.end({740,358});marks.push_back({1,{570,126},{492,201}});paintSelection();GdiFlush();canvas.save(L"ui.png");
    soundMode=3;
    for(int i=0;i<ui::Count;i++){
        ui::current=ui::Language(i);
        paintSelection();GdiFlush();canvas.save(wstring(ui::tags[i])+L"-selection.png");
    }
    soundMode=0;ui::current=ui::English;
    auto layout=tool();
    auto t=layout.bounds;
    const int centers[]={66,181,293,379,431,483,535,584};
    const int actions[]={1,8,2,4,5,6,7,3};
    for(int i=0;i<8;i++)
        assert(action({t.left+layout.pixels(centers[i]),t.top+layout.pixels(28)})==actions[i]);
    marks.push_back({3,{170,130},{230,180}});
    Surface saved;saved.crop(desktop,sel.r);
    {Graphics g(saved.dc);drawMarks(g,-sel.r.left,-sel.r.top);}
    assert(GetPixel(saved.dc,180-sel.r.left,140-sel.r.top)==RGB(12,17,23));
    marks.pop_back();assert(marks.size()==1);marks.clear();
    rec.ready=true;
    canvas.init(279,48);paintRecording();GdiFlush();canvas.save(L"bar.png");
    desktop.reset();canvas.reset();
}


void testFrameTimer(){
    FrameTimer timer;
    auto checkDeadline=[&]{
        auto due=FrameTimer::Clock::now()+std::chrono::milliseconds(10);
        timer.wait(due);
        assert(FrameTimer::Clock::now()>=due);
        timer.wait(due); // A missed deadline must not wrap into a long wait.
    };
    checkDeadline();
    if(timer.timer){CloseHandle(timer.timer);timer.timer=nullptr;}
    checkDeadline();
    puts("Frame timer and fallback OK");
}

void testBackpressure(){
    // Hold the sink for longer than the clip, with space for only four frames.
    // No desktop, microphone or speaker access is needed.
    Surface frame;frame.init(320,240);
    memset(frame.pixels,55,320*240*4);
    Sound tone;tone.mask=1;
    testDelayMs=760;
    Pipeline pipe(L"slow.mp4",320,240,true);
    pipe.limit=4;
    FrameStream flow(pipe,frame,tone);
    for(int tick=0;tick<18;++tick){
        for(int i=0;i<1600;++i)for(int c=0;c<2;c++)
            tone.system.queue.push_back(float(.25*sin((1600*tick+i)*6.2831853*440/48000)));
        flow.tick(tick,pipe.available());
    }
    assert(flow.submitted==4 && flow.next==18);
    assert(flow.pcm.size()==14*3200);
    flow.finish();testDelayMs=0;
    assert(flow.submitted==18 && flow.pcm.empty());
    puts("Slow sink stop at 600ms, audio tail OK");
    bool failed=false;
    try{flow.tick(400,false);}catch(HRESULT e){failed=(e==HRESULT_FROM_WIN32(ERROR_TIMEOUT));}
    assert(failed);
    // Inject a device failure after two valid frames. The pipeline must finalize
    // already captured audio and video on stack unwinding.
    try{
        Pipeline partial(L"partial.mp4",320,240,true);
        FrameStream stream(partial,frame,tone);
        stream.tick(0,true);stream.tick(1,true);
        throw AUDCLNT_E_DEVICE_INVALIDATED;
    }catch(HRESULT e){assert(e==AUDCLNT_E_DEVICE_INVALIDATED);}
    assert(fs::file_size(L"partial.mp4")>0);
    puts("Simulated audio device interruption finalized");
}


void testMix(){
    Sound s;
    s.mask=3;
    s.system.queue={0.5f,-0.5f,1.f,-1.f};
    s.mic.queue={-0.5f,0.75f,1.f,-1.f};
    short pcm[6]={};
    s.mix(pcm,6);
    assert(pcm[0]==0 && pcm[1]==5242);
    assert(pcm[2]==32767 && pcm[3]==-32767);
    assert(pcm[4]==0 && pcm[5]==0);
    puts("PCM mixing, clipping and silence OK");
}

int main(){
    _set_error_mode(_OUT_TO_STDERR);
    CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token;
    Gdiplus::GdiplusStartup(&token,&input,nullptr);
    try{
        testLanguages();testPreferences();testSelection();testToolbarFit();testBadges();testUi();puts("UI rendering and button targets OK");
        testMix();testFrameTimer();
        check(MFStartup(MF_VERSION));
        Surface s,c;
        s.init(400,300);
        RECT top{0,0,400,150},bot{0,150,400,300};
        HBRUSH topBrush=CreateSolidBrush(RGB(255,0,0)),blue=CreateSolidBrush(RGB(0,0,255));
        FillRect(s.dc,&top,topBrush);FillRect(s.dc,&bot,blue);
        DeleteObject(topBrush);DeleteObject(blue);
        c.crop(s,{40,30,360,270});
        c.save(L"test.png");
        Encoder e;e.open(L"test.mp4",320,240);
        for(int i=0;i<60;i++) e.write(c,i*10000000LL/30,10000000/30);
        e.finish();
        puts("video encode OK");
        Encoder a;Sound tone;tone.mask=3;
        a.open(L"sound.mp4",320,240,true);
        for(int i=0;i<60;++i){
            a.write(c,i*10000000LL/30,10000000/30);
            for(int n=i*1600;n<(i+1)*1600;n++)for(int ch=0;ch<2;ch++){
                tone.system.queue.push_back(float(0.45*sin(n*6.2831853*440/48000)));
                tone.mic.queue.push_back(float(0.45*sin(n*6.2831853*880/48000)));
            }
            a.audio.writeTo(a.writer.Get(),tone,(i+1)*1600);
        }
        a.finish();puts("audio mix OK");testBackpressure();
    }catch(HRESULT hr){printf("error %08lx\n",hr);return 1;}
    MFShutdown();Gdiplus::GdiplusShutdown(token);CoUninitialize();
}



