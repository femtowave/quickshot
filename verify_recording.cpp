// Record the real screen through the app's own window procedure.
// Needs an interactive desktop. Exits with 1 if any check fails.
#define QUICKSHOT_TEST
#define NOMINMAX
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <cstdio>
#include <powrprof.h>
#include <imm.h>
#pragma comment(lib,"powrprof.lib")
#pragma comment(lib,"imm32.lib")
static int warnings=0;
#define MessageBoxW(w,text,...) (++warnings,wprintf(L"warning: %ls\n",text),IDOK)
#include "main.cpp"

static int failures=0;
void expect(bool ok,const char* what){
    printf("%s %s\n",ok?"PASS":"FAIL",what);fflush(stdout);
    if(!ok)++failures;
}
void pump(int ms,bool untilReady=false){
    auto end=GetTickCount64()+ms;
    do{
        MSG m;while(PeekMessageW(&m,nullptr,0,0,PM_REMOVE)){TranslateMessage(&m);DispatchMessageW(&m);}
        if(untilReady && mode==Ready)return;
        Sleep(5);
    }while(GetTickCount64()<end);
}
bool awake(){
    ULONG state=0;
    CallNtPowerInformation(SystemExecutionState,nullptr,0,&state,sizeof(state));
    return (state&ES_DISPLAY_REQUIRED) && (state&ES_SYSTEM_REQUIRED);
}
void startRecording(){
    begin();
    sel.r=box(40,40,640,360);
    record();
    for(int i=0;i<1000 && mode==Record && !rec.ready;i++)pump(10);
}
double seconds(const wstring& file){
    ComPtr<IMFSourceReader> reader;PROPVARIANT v;PropVariantInit(&v);
    if(FAILED(MFCreateSourceReaderFromURL(file.c_str(),nullptr,&reader)))return -1;
    if(FAILED(reader->GetPresentationAttribute((DWORD)MF_SOURCE_READER_MEDIASOURCE,MF_PD_DURATION,&v)))return -1;
    return v.uhVal.QuadPart/1e7;
}
int main(){
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    GdiplusStartupInput input;ULONG_PTR token;GdiplusStartup(&token,&input,nullptr);
    MFStartup(MF_VERSION);
    captureDirectory=(fs::current_path()/L"recordings").wstring();
    captureDirectory+=L"-"+std::to_wstring(GetCurrentProcessId())+L"-"+std::to_wstring(GetTickCount64());
    if(!fs::create_directory(captureDirectory))return 1;
    WNDCLASSW wc={};wc.lpfnWndProc=procedure;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=ClassName;
    RegisterClassW(&wc);
    wnd=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,ClassName,L"QuickShot",WS_POPUP,0,0,1,1,nullptr,nullptr,wc.hInstance,nullptr);
    if(!wnd)return 1;

    // With an input method attached, letters arrive as VK_PROCESSKEY and R does nothing.
    HIMC ime=ImmGetContext(wnd);
    expect(!ime,"Letter shortcuts bypass Chinese input methods");
    if(ime)ImmReleaseContext(wnd,ime);

    expect(!awake(),"The display may sleep while idle");
    startRecording();
    expect(mode==Record && rec.ready,"Recording starts");
    pump(1500);
    expect(awake(),"Recording keeps the PC and display awake");
    pauseRec();pump(1500);pauseRec();pump(1500);
    unsigned total=rec.ms*30/1000,lost=rec.dropped;
    stop();pump(10000,true);
    double length=seconds(rec.result);
    printf("%.2f seconds, %u of %u frames skipped\n",length,lost,total);
    expect(mode==Ready && warnings==0 && length>2.5 && length<3.6,"The clip leaves out the pause");
    expect(lost<=std::max(3u,total/10),"The frame clock is on time");
    expect(!awake(),"The display may sleep again afterwards");

    // Losing the capture or the disk space must keep what was recorded.
    startRecording();pump(1000);
    fullDisk=true;pump(10000,true);
    expect(mode==Ready && warnings==0 && rec.early && seconds(rec.result)>0.5,"A disk that fills up stops and saves the recording");
    startRecording();
    expect(mode==Select && sel.valid() && warnings==1,"A full disk preserves the selection and reports a warning");dismiss();
    fullDisk=false;warnings=0;
    startRecording();pump(1000);
    failGrab=true;pump(10000,true);failGrab=false;
    printf("%.2f seconds before the capture failed\n",seconds(rec.result));
    expect(mode==Ready && warnings==0 && rec.early && seconds(rec.result)>0.5,"A failed capture keeps the recording");

    startRecording();pump(1000);
    SendMessageW(wnd,WM_DISPLAYCHANGE,32,MAKELPARAM(1024,768));pump(10000,true);
    expect(mode==Ready && warnings==0 && rec.early && seconds(rec.result)>0.5,"A display change is reported as an early stop");

    // With nothing recorded, no file is left behind.
    begin();sel.r=box(40,40,640,360);failGrab=true;record();pump(10000,true);failGrab=false;
    expect(mode==Ready && warnings==1 && !fs::exists(rec.result) && !fs::exists(rec.result+L".part.mp4"),"A recording without frames leaves no file");
    warnings=0;

    // A click with a tool selected leaves no invisible mark behind.
    begin();sel.r=box(40,40,640,360);editTool(1);
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(300,200));procedure(wnd,WM_LBUTTONUP,0,MAKELPARAM(300,200));
    expect(marks.empty(),"A click draws no mark");
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(300,200));procedure(wnd,WM_LBUTTONUP,0,MAKELPARAM(340,260));
    expect(marks.size()==1,"A drag draws a mark");
    dismiss();
    EnableWindow(wnd,FALSE);begin();
    expect(mode==Ready,"The shortcut waits while a dialog is open");
    EnableWindow(wnd,TRUE);

    // Exercise the real dialog controls without using the user's clipboard.
    begin();sel.r=box(40,40,640,360);
    auto fill=[](HWND,UINT,UINT_PTR timer,DWORD){
        auto dialog=GetActiveWindow();
        if(dialog && GetDlgItem(dialog,10)){
            KillTimer(nullptr,timer);
            SetDlgItemTextW(dialog,10,penMode==5?L"標註 123":L"512 x 280");
            PostMessageW(dialog,WM_COMMAND,IDOK,0);
        }
    };
    const auto badge=layoutBadges(sel.r,monitor({sel.r.right-1,sel.r.bottom-1}),monitor({sel.r.left,sel.r.top}),tool()).size;
    const auto initialArea=sel.r;
    auto chooseOutput=[](HWND,UINT,UINT_PTR timer,DWORD){
        auto dialog=GetActiveWindow();
        if(!dialog || !GetDlgItem(dialog,11))return;
        KillTimer(nullptr,timer);
        SendDlgItemMessageW(dialog,11,CB_SETCURSEL,2,0);
        SendMessageW(dialog,WM_COMMAND,MAKEWPARAM(11,CBN_SELCHANGE),0);
        PostMessageW(dialog,WM_COMMAND,IDOK,0);
    };
    SetTimer(nullptr,0,100,chooseOutput);
    procedure(wnd,WM_LBUTTONDOWN,0,MAKELPARAM(badge.left+1,badge.top+1));
    expect(screenshotOutput.choice==2 && EqualRect(&sel.r,&initialArea),"Size badge preserves the selected area");
    SetTimer(nullptr,0,100,fill);
    procedure(wnd,WM_KEYDOWN,'D',0);
    expect(width(sel.r)==512 && height(sel.r)==280,"Exact size dialog");
    penMode=5;SetTimer(nullptr,0,100,fill);placeLabel({80,80});
    expect(marks.size()==1 && marks[0].text==L"標註 123","Unicode label");
    Input review{L"OCR",L"Review",true};SetTimer(nullptr,0,100,fill);
    expect(prompt(review) && review.value==L"標註 123","OCR review dialog edits text");
    picture(Output::Pin);
    auto pin=FindWindowW(L"QuickShot.Pin",nullptr);
    expect(mode==Ready && pin && IsWindowVisible(pin),"Pinned image is visible");
    if(pin){
        RECT before,after;GetWindowRect(pin,&before);
        SendMessageW(pin,WM_MOUSEWHEEL,MAKEWPARAM(0,120),0);
        GetWindowRect(pin,&after);
        expect(width(after)>width(before),"Wheel zoom");
        SendMessageW(pin,WM_RBUTTONUP,0,0);
        expect(!IsWindow(pin),"Pin closed");
    }
    delayed=true;begin();sel.r=box(40,40,640,360);
    expect(screenshotOutput.choice==0,"Next screenshot defaults to original size");
    record();expect(countdown==3 && mode==Select,"Delayed start armed");
    pump(3450);expect(mode==Record && !countdown,"Delayed start fired");
    pump(500);stop();pump(10000,true);delayed=false;
    expect(mode==Ready && seconds(rec.result)>0,"Delayed start video");

    // Windows ends the process right after this message returns.
    startRecording();pump(1000);
    SendMessageW(wnd,WM_ENDSESSION,TRUE,0);
    auto clip=rec.result;
    length=seconds(clip);
    printf("%.2f seconds after sign-out\n",length);
    expect(length>0.5,"Signing out saves the recording");
    stop();pump(10000,true);
    DestroyWindow(wnd);
    MFShutdown();GdiplusShutdown(token);
    for(auto& item:fs::directory_iterator(captureDirectory)){
        if(item.path().extension()==L".mp4")fs::remove(item.path());
    }
    fs::remove(captureDirectory);
    return failures!=0;
}

