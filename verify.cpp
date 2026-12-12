#include "main.cpp"
#include <cassert>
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
    auto t=tool();assert(action({t.left+20,t.top+22})==1);
    assert(action({t.left+169,t.top+22})==2);
    assert(action({t.left+480,t.top+22})==3);
    canvas.init(279,48);paintRecording();GdiFlush();canvas.save(L"bar.png");
    desktop.reset();canvas.reset();
}


int main(){
    CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token;
    Gdiplus::GdiplusStartup(&token,&input,nullptr);
    try{
        testSelection();testUi();check(MFStartup(MF_VERSION));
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
        a.finish();puts("audio mix OK");
    }catch(HRESULT hr){printf("error %08lx\n",hr);return 1;}
    MFShutdown();Gdiplus::GdiplusShutdown(token);CoUninitialize();
}



