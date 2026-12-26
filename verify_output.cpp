// Exercise the real selection handlers and PNG encoder with an isolated clipboard
// and Pictures folder. Never replace the desktop user's clipboard in tests.
#define NOMINMAX
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shlobj.h>
#include <cassert>
#include <crtdbg.h>
#include <filesystem>
#include <string>
namespace fake {
    std::filesystem::path root;
    HGLOBAL image=nullptr;
    HWND owner=nullptr;
    int lookups=0,copies=0,warnings=0;
    bool busy=false,denySave=false;
    int modifier=0;
    BOOL open(HWND window){if(busy)return FALSE;owner=window;return TRUE;}
    BOOL empty(){if(image)GlobalFree(image);image=nullptr;return TRUE;}
    HANDLE put(UINT format,HANDLE data){
        assert(format==CF_DIB);++copies;image=data;return data;
    }
    HRESULT folder(REFKNOWNFOLDERID id,DWORD,HANDLE,PWSTR* path){
        assert(id==FOLDERID_Pictures);++lookups;
        if(denySave)return E_ACCESSDENIED;
        auto bytes=(root.native().size()+1)*sizeof(wchar_t);
        *path=(PWSTR)CoTaskMemAlloc(bytes);assert(*path);
        memcpy(*path,root.c_str(),bytes);return S_OK;
    }
}
#define OpenClipboard fake::open
#define EmptyClipboard fake::empty
#define SetClipboardData fake::put
#define CloseClipboard() ((void)0)
#define GetClipboardOwner() fake::owner
#define SHGetKnownFolderPath fake::folder
#define MessageBoxW(...) (++fake::warnings)
#define Shell_NotifyIconW(...) ((void)0)
#define GetKeyState(k) (fake::modifier==(k)?-1:0)
// Force all saved screenshots to share one timestamp, even on a fast clock.
#define GetLocalTime(t) (*(t)=SYSTEMTIME{2026,12,0,26,12,0,0,0})
#include "main.cpp"

void selectSample(){
    assert(mode==Ready);
    mode=Select;
    desk=box(0,0,800,480);
    desktop.init(800,480);canvas.init(800,480);
    { Graphics g(desktop.dc); g.Clear(Color(255,255,255)); }
    sel.init(800,480,{0,0});sel.r=box(100,60,480,160);
    marks={{3,{110,80},{150,120}}};
}
void press(int keyCode,int mod=0){
    fake::modifier=mod;
    procedure(wnd,WM_KEYDOWN,keyCode,0);
    fake::modifier=0;
}
void clickTool(int center){
    auto bar=tool();
    int x=bar.bounds.left+bar.pixels(center),y=bar.bounds.top+bar.pixels(28);
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(x,y));
}
void assertImage(){
    auto header=(BITMAPINFOHEADER*)GlobalLock(fake::image);
    assert(header && header->biWidth==480 && header->biHeight==160);
    auto data=(DWORD*)(header+1);
    assert((data[(159-30)*480+20]&0xffffff)==0x0c1117);
    assert((data[(159-130)*480+20]&0xffffff)==0xffffff);
    GlobalUnlock(fake::image);
}
void checkOneFile(){
    auto dir=fake::root/L"QuickShot";
    int n=0;
    for(auto& f:fs::directory_iterator(dir)){
        assert(f.path().extension()==L".png");++n;
        {
            Bitmap b(f.path().c_str());Color c;
            assert(b.GetWidth()==480 && b.GetHeight()==160);
            assert(b.GetPixel(20,30,&c)==Ok && c.GetValue()==0xff0c1117);
            assert(b.GetPixel(20,130,&c)==Ok && c.GetValue()==0xffffffff);
        }
        fs::remove(f.path());
    }
    assert(n==1);
    fs::remove(dir);
}
int main(){
    _set_error_mode(_OUT_TO_STDERR);
    GdiplusStartupInput input;ULONG_PTR token;
    assert(GdiplusStartup(&token,&input,nullptr)==Ok);
    wnd=CreateWindowW(L"STATIC",L"",WS_POPUP,0,0,1,1,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    assert(wnd);
    fake::root=fs::current_path()/(L"output-test-"+std::to_wstring(GetCurrentProcessId()));
    assert(fs::create_directory(fake::root));
    for(int i=0;i<3;i++){
        ui::current=ui::Language(i);
        selectSample();press(VK_RETURN);
        assert(mode==Ready && pending && fake::copies==3*i+1);assertImage();
        selectSample();press('C',VK_CONTROL);
        assert(mode==Ready && pending && fake::copies==3*i+2);assertImage();
        selectSample();clickTool(66);
        assert(mode==Ready && pending && fake::copies==3*i+3);assertImage();
        assert(fake::lookups==0 && fs::is_empty(fake::root));
    }
    puts("Copy button, Enter and Ctrl+C in 3 languages: 9 copies, 0 path lookups, 0 files");
    fake::busy=true;selectSample();press(VK_RETURN);
    assert(fake::warnings==1 && mode==Select && sel.valid() && !fake::lookups);
    press(VK_ESCAPE);assert(fs::is_empty(fake::root) && mode==Ready);
    fake::busy=false;
    fake::denySave=true;saveLast();
    assert(fake::warnings==2 && pending && fs::is_empty(fake::root));
    fake::denySave=false;saveLast();checkOneFile();
    assert(!pending);saveLast();assert(fs::is_empty(fake::root));
    selectSample();clickTool(181);checkOneFile();
    selectSample();press('S',VK_CONTROL);checkOneFile();
    selectSample();press(VK_RETURN,VK_SHIFT);checkOneFile();
    assert(fake::copies==9);assertImage();
    selectSample();press(VK_RETURN);assert(pending);
    procedure(wnd,WM_DESTROYCLIPBOARD,0,0);assert(!pending);
    saveLast();assert(fs::is_empty(fake::root));
    selectSample();press(VK_RETURN);assert(pending);
    fake::owner=nullptr;saveLast();assert(!pending && fs::is_empty(fake::root));
    puts("Busy clipboard, cancel, save retry, tray, Save, Ctrl+S, Shift+Enter, mask pixels and clipboard replacement OK");
    auto custom=fake::root/L"自選 PNG folder";
    fs::create_directory(custom);captureDirectory=custom.wstring();
    assert(SUCCEEDED(verifyDirectory(captureDirectory)) && fs::is_empty(custom));
    assert(FAILED(verifyDirectory((custom/L"missing").wstring())));
    int originalLookups=fake::lookups;
    selectSample();press(VK_RETURN);assert(fs::is_empty(custom));
    saveLast();
    int files=0;
    for(auto& f:fs::directory_iterator(custom)){
        assert(f.path().extension()==L".png");
        {Bitmap bitmap(f.path().c_str());assert(bitmap.GetWidth()==480 && bitmap.GetHeight()==160);}
        ++files;fs::remove(f.path());
    }
    assert(files==1 && originalLookups==fake::lookups);
    assert(fs::path(filename(true)).parent_path()==custom && originalLookups==fake::lookups);fs::remove(custom);
    puts("Custom Unicode PNG directory, write probe cleanup and no autosave OK");
    selectSample();
    press('R');
    assert(mode==Select && marks.size()==1);
    press(VK_DELETE);assert(marks.empty());
    fake::warnings=0;
    press('R');assert(mode==Select && fake::warnings==1);
    assert(fs::create_directory(custom));
    delayed=true;press('R');assert(countdown==3 && mode==Select);
    press(VK_ESCAPE);assert(countdown==0 && mode==Select);
    delayed=false;
    remember();RECT savedArea=sel.r;sel.r={};press(VK_F2);assert(EqualRect(&savedArea,&sel.r));
    press('N');
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(220,144));
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(295,144));
    assert(marks.size()==2 && marks[1].text==L"2");
    press('Z',VK_CONTROL);assert(marks.size()==1);
    press(VK_DELETE);assert(marks.empty() && penMode==0);
    auto bar=tool();
    auto badges=layoutBadges(sel.r,monitor({sel.r.right-1,sel.r.bottom-1}),monitor({sel.r.left,sel.r.top}),bar);
    assert(action({badges.audio.left+1,badges.audio.top+1})==9);
    for(int i=0;i<5;i++){
        RECT button=extraButton(bar,badges,i);
        assert(action({button.left+1,button.top+1})==11+i);
    }
    marks={{3,{110,80},{150,120}},{7,{110,80},{180,130}},{8,{110,80},{170,130}},{5,{185,82},{185,82},RGB(10,10,10),6,L"QuickShot 2026"}};
    press(VK_RETURN);assertImage();
    puts("Folder loss, recording confirmation, countdown, recall, badge hits, numbering and mask precedence OK");
    Surface a,b;a.init(80,80);b.init(80,80);
    for(int y=0;y<80;y++){
        memset(a.pixels+y*320,y,320);memset(b.pixels+y*320,y+30,320);
    }
    assert(overlapRows(a,b)==50 && overlapRows(a,a)==0);
    memset(b.pixels,0,80*320);assert(overlapRows(a,b)==0);
    puts("Scroll overlap, duplicate and mismatch checks OK");

    std::thread worker([]{
        try{
            auto text=recognize(pending->pixels,pending->w,pending->h,L"en-US");
            printf("OCR word found: %d\n",int(text.find(L"QuickShot")!=wstring::npos));
            printf("OCR digits found: %d\n",int(text.find(L"2026")!=wstring::npos));
        }catch(...){puts("OCR unavailable");}
    });worker.join();
    pending.reset();fs::remove(custom);


    captureDirectory.clear();
    for(int i=1;i<=4;++i){
        ScreenshotOutput out{i,true,{}};
        auto wide=out.pixels(1600,900),portrait=out.pixels(900,1600);
        auto expected=ScreenshotOutput::sizes[i-1];
        assert(wide.w==expected.w && wide.h==expected.h);
        assert(portrait.w==expected.h && portrait.h==expected.w);
    }
    ScreenshotOutput customSize{5,true,{600,400}};
    assert(customSize.pixels(480,160).h==200);
    customSize.custom={16384,16384};
    assert(!customSize.pixels(480,160).w);

    selectSample();
    auto before=sel.r;
    SizeTemplate dialog;
    auto h=CreateDialogIndirectParamW(GetModuleHandleW(nullptr),&dialog.d,wnd,sizeProc,0);
    assert(h);
    SendDlgItemMessageW(h,11,CB_SETCURSEL,5,0);
    SendMessageW(h,WM_COMMAND,MAKEWPARAM(11,CBN_SELCHANGE),0);
    SetDlgItemTextW(h,12,L"0 x 50");
    assert(!IsWindowEnabled(GetDlgItem(h,IDOK)));
    SetDlgItemTextW(h,12,L"240 × 120");
    assert(updateSize(h,false) && screenshotOutput.choice==0);
    assert(updateSize(h,true) && EqualRect(&before,&sel.r));
    DestroyWindow(h);
    press(VK_RETURN);
    auto header=(BITMAPINFOHEADER*)GlobalLock(fake::image);
    assert(header && header->biWidth==240 && header->biHeight==80);
    auto data=(DWORD*)(header+1);
    assert((data[(79-15)*240+10]&0xffffff)==0x0c1117);
    assert((data[0]&0xffffff)==0xffffff);
    GlobalUnlock(fake::image);
    assert(pending && pending->w==240 && pending->h==80);
    saveLast();
    assert(!pending && fs::exists(lastFile));
    const auto originalPng=lastFile;
    selectSample();
    screenshotOutput={5,false,{960,480}};
    press('S',VK_CONTROL);
    assert(mode==Ready && lastFile!=originalPng && fs::exists(originalPng));
    int checked=0;
    for(auto& f:fs::directory_iterator(fake::root/L"QuickShot")){
        {
            Bitmap png(f.path().c_str()); Color c;
            assert((png.GetWidth()==240 && png.GetHeight()==80) || (png.GetWidth()==960 && png.GetHeight()==480));
            assert(png.GetPixel(png.GetWidth()/24,png.GetHeight()/5,&c)==Ok && c.GetValue()==0xff0c1117);
            assert(png.GetPixel(0,0,&c)==Ok && c.GetValue()==0xffffffff);
            checked+=png.GetWidth()==240?1:2;
        }
        fs::remove(f.path());
    }
    assert(checked==3);
    fs::remove(fake::root/L"QuickShot");
    puts("Screenshot presets, dialog, locked clipboard, save last, exact PNG and scaled masks OK");
    fake::empty();fs::remove(fake::root);
    DestroyWindow(wnd);GdiplusShutdown(token);
}


