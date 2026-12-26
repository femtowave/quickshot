#include "selection.h"
#include "language.h"
#include <shellapi.h>
#include <shlwapi.h>
#pragma comment(lib,"shlwapi.lib")
#include <imm.h>
#include <memory>
#include <commdlg.h>
std::wstring recognize(unsigned char*,int,int,const wchar_t*);
using namespace Gdiplus;

namespace {
constexpr UINT Tray=WM_APP+1, ShowShot=WM_APP+3;
constexpr int PauseId=2;
constexpr wchar_t ClassName[]=L"QuickShot.Client.1";
HWND wnd;
UINT taskbar;
NOTIFYICONDATAW tray={};
RECT desk;
Selection sel;
Surface desktop,canvas;
// Keep only the cropped, annotated image, and only while we own the clipboard.
std::shared_ptr<Surface> pending;
enum class Output { Clipboard, File, Pin, OCR };
Recording rec;
enum Mode {Ready,Select,Record,Finishing};
Mode mode=Ready;
bool quit=false,withCursor=true;
wstring key;
float scale=1;
int px(int n){return int(n*scale+0.5f);}
const Color mint(169,217,199),white(251,249,242),dim(188,201,201),ink(29,45,54),red(255,139,116);


int soundMode=0, binding=-1, preferred=0;
bool pauseKey=false;
struct Shortcut {UINT mod,vk;const wchar_t* name;};
const Shortcut choices[]={
    {MOD_ALT,'S',L"Alt + S"},
    {MOD_CONTROL|MOD_ALT,'S',L"Ctrl + Alt + S"},
    {MOD_ALT|MOD_SHIFT,'S',L"Alt + Shift + S"},
    {MOD_CONTROL|MOD_ALT,'Q',L"Ctrl + Alt + Q"},
    {0,VK_F8,L"F8"}};
const wchar_t* audioName(int i){
    static constexpr ui::Phrase names[]={ui::silent,ui::systemAudio,ui::microphone,ui::mixed};
    return names[i]();
}
const wchar_t* prefKey=ui::settings;
void saveKey(){
    DWORD v=(DWORD)preferred;
    RegSetKeyValueW(HKEY_CURRENT_USER,prefKey,L"Hotkey",REG_DWORD,&v,sizeof(v));
}
bool bindKey(int i){
    if(i==binding)return true;
    auto c=choices[i];
    // Keep the current binding alive if a requested replacement is busy.
    if(!RegisterHotKey(wnd,10+i,c.mod|MOD_NOREPEAT,c.vk))return false;
    if(binding>=0)UnregisterHotKey(wnd,10+binding);
    binding=i;key=c.name;
    if(tray.cbSize){
        tray.uFlags=NIF_TIP;
        wcsncpy_s(tray.szTip,(L"QuickShot   "+key).c_str(),_TRUNCATE);
        Shell_NotifyIconW(NIM_MODIFY,&tray);
    }
    return true;
}
void setupKey(){
    DWORD val=0,len=sizeof(val);
    if(RegGetValueW(HKEY_CURRENT_USER,prefKey,L"Hotkey",RRF_RT_REG_DWORD,nullptr,&val,&len)==ERROR_SUCCESS && val<5)
        preferred=val;
    if(!bindKey(preferred) && !bindKey(1) && !bindKey(2) && !bindKey(3))key=ui::trayHint();
    SetTimer(wnd,2,4000,nullptr);
}

COLORREF tint=RGB(255,83,63);
int stroke=4;
struct Mark {int kind;POINT a,b;COLORREF color=RGB(255,83,63);int weight=4;wstring text={};};
#include "effects.h"
std::vector<Mark> marks;
int penMode=0;
bool drawing=false;
void drawMarks(Graphics& g,int dx,int dy){
    auto st=g.Save();
    g.TranslateTransform((REAL)dx,(REAL)dy);
    g.SetClip(Rect(sel.r.left,sel.r.top,width(sel.r),height(sel.r)));

    AdjustableArrowCap cap(4,5,true);

    SolidBrush black(Color(12,17,23));
    // Draw opaque redactions last, even if another effect overlaps them.
    for(int pass=0;pass<2;pass++)for(auto &a:marks){
        if((a.kind==3)!=(pass==1))continue;
        Color c;c.SetFromCOLORREF(a.color);
        Pen line(c,a.weight*scale),arrow(c,a.weight*scale);
        arrow.SetCustomEndCap(&cap);
        int x=std::min(a.a.x,a.b.x),y=std::min(a.a.y,a.b.y);
        int w=abs(a.a.x-a.b.x),h=abs(a.a.y-a.b.y);
        if(a.kind==7 || a.kind==8){
            try{filterMark(g,x,y,w+1,h+1,a.kind==8);}
            catch(...){g.FillRectangle(&black,x,y,w+1,h+1);}
        }
        if(a.kind==5 || a.kind==6){
            int size=px(13+2*a.weight),radius=size;
            SolidBrush fill(c),light(Color(255,255,255)),dark(Color(0,0,0));
            Font font(ui::current==ui::English?L"Segoe UI":ui::current==ui::Traditional?L"Microsoft JhengHei UI":L"Microsoft YaHei UI",REAL(size),FontStyleBold,UnitPixel);
            if(a.kind==6){
                g.FillEllipse(&fill,x-radius,y-radius,2*radius,2*radius);
                StringFormat fmt;fmt.SetAlignment(StringAlignmentCenter);fmt.SetLineAlignment(StringAlignmentCenter);
                g.DrawString(a.text.c_str(),-1,&font,PointF(REAL(x),REAL(y)),&fmt,
                    c.GetR()*3+c.GetG()*6+c.GetB()>1500?&dark:&light);
            }else{
                g.DrawString(a.text.c_str(),-1,&font,PointF(REAL(x+1),REAL(y+1)),&dark);
                g.DrawString(a.text.c_str(),-1,&font,PointF(REAL(x),REAL(y)),&fill);
            }
        }
        if(a.kind==1)g.DrawLine(&arrow,int(a.a.x),int(a.a.y),int(a.b.x),int(a.b.y));
        if(a.kind==2)g.DrawRectangle(&line,x,y,w,h);
        if(a.kind==3){g.SetSmoothingMode(SmoothingModeNone);g.FillRectangle(&black,x,y,w+1,h+1);g.SetSmoothingMode(SmoothingModeAntiAlias);}
    }
    g.Restore(st);
}
void endPen(){
    drawing=false;if(GetCapture()==wnd)ReleaseCapture();
}
void editTool(int which){
    if(which==4){if(!marks.empty())marks.pop_back();}
    else penMode=penMode==which?0:which;
    InvalidateRect(wnd,nullptr,FALSE);
}

void notify(const wstring&, const wstring&,bool);
void warn(const wstring&);
wstring captureDirectory;
// Keep the 1.2.2 preference when upgrading.
constexpr wchar_t pngSetting[]=L"PngDirectory";
void loadCaptureDirectory(){
    wchar_t buffer[32768]={};DWORD bytes=sizeof(buffer);
    if(RegGetValueW(HKEY_CURRENT_USER,prefKey,pngSetting,RRF_RT_REG_SZ,nullptr,buffer,&bytes)==ERROR_SUCCESS
       && fs::path(buffer).is_absolute())captureDirectory=buffer;
}
HRESULT verifyDirectory(const wstring& directory){
    GUID guid;wchar_t name[40];
    HRESULT result=CoCreateGuid(&guid);
    if(FAILED(result))return result;
    if(!StringFromGUID2(guid,name,40))return E_FAIL;
    auto probe=fs::path(directory)/(wstring(L".QuickShot-")+name+L".tmp");
    HANDLE file=CreateFileW(probe.c_str(),GENERIC_WRITE|DELETE,0,nullptr,CREATE_NEW,
                            FILE_ATTRIBUTE_TEMPORARY|FILE_FLAG_DELETE_ON_CLOSE,nullptr);
    if(file==INVALID_HANDLE_VALUE)return HRESULT_FROM_WIN32(GetLastError());
    DWORD count=0;
    if(!WriteFile(file,"x",1,&count,nullptr))result=HRESULT_FROM_WIN32(GetLastError());
    else if(count!=1)result=E_FAIL;
    CloseHandle(file);
    return result;
}
void chooseCaptureDirectory(){
    ComPtr<IFileOpenDialog> picker;
    HRESULT result=CoCreateInstance(CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&picker));
    FILEOPENDIALOGOPTIONS options{};
    if(SUCCEEDED(result))result=picker->GetOptions(&options);
    if(SUCCEEDED(result))result=picker->SetOptions(options|FOS_PICKFOLDERS|FOS_FORCEFILESYSTEM|FOS_PATHMUSTEXIST|FOS_NOCHANGEDIR);
    if(SUCCEEDED(result))result=picker->SetTitle(ui::chooseFolder());
    if(SUCCEEDED(result))result=picker->Show(wnd);
    if(result==HRESULT_FROM_WIN32(ERROR_CANCELLED))return;
    ComPtr<IShellItem> item;
    if(SUCCEEDED(result))result=picker->GetResult(&item);
    PWSTR raw=nullptr;
    if(SUCCEEDED(result))result=item->GetDisplayName(SIGDN_FILESYSPATH,&raw);
    if(FAILED(result)){CoTaskMemFree(raw);warn(ui::folderError());return;}
    wstring path(raw);CoTaskMemFree(raw);
    result=verifyDirectory(path);
    if(FAILED(result)){warn(wstring(ui::unwritable())+L"\n"+path+L"\n"+std::to_wstring(HRESULT_CODE(result)));return;}
    auto status=RegSetKeyValueW(HKEY_CURRENT_USER,prefKey,pngSetting,REG_SZ,path.c_str(),DWORD((path.size()+1)*sizeof(wchar_t)));
    if(status!=ERROR_SUCCESS){warn(ui::preferenceError());return;}
    captureDirectory=path;notify(ui::chooseFolder(),path,false);
}
wstring folder(bool movie){
    if(!captureDirectory.empty())return captureDirectory;
    PWSTR path=nullptr;
    check(SHGetKnownFolderPath(movie?FOLDERID_Videos:FOLDERID_Pictures,KF_FLAG_CREATE,nullptr,&path));
    wstring dir=wstring(path)+L"\\QuickShot";
    CoTaskMemFree(path);
    fs::create_directories(dir);
    return dir;
}
wstring filename(bool movie){
    SYSTEMTIME t;GetLocalTime(&t);
    wchar_t s[80];
    swprintf_s(s,L"\\QuickShot_%04u%02u%02u_%02u%02u%02u_%03u.%s",
        t.wYear,t.wMonth,t.wDay,t.wHour,t.wMinute,t.wSecond,t.wMilliseconds,movie?L"mp4":L"png");
    return (fs::path(folder(movie))/(s+1)).wstring();
}
void notify(const wstring& title, const wstring& note,bool error=false){
    tray.uFlags=NIF_INFO;
    tray.dwInfoFlags=error?NIIF_WARNING:NIIF_INFO|NIIF_NOSOUND;
    wcsncpy_s(tray.szInfoTitle,title.c_str(),_TRUNCATE);
    wcsncpy_s(tray.szInfo,note.c_str(),_TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY,&tray);
}
void addIcon(){
    tray.cbSize=sizeof(tray);tray.hWnd=wnd;tray.uID=1;
    tray.uCallbackMessage=Tray;
    tray.hIcon=LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(1));
    tray.uFlags=NIF_ICON|NIF_MESSAGE|NIF_TIP;
    wcsncpy_s(tray.szTip,(L"QuickShot   "+key).c_str(),_TRUNCATE);
    Shell_NotifyIconW(NIM_ADD,&tray);
}
void warn(const wstring& message){
    MessageBoxW(wnd,message.c_str(),L"QuickShot",MB_OK|MB_ICONWARNING|MB_TOPMOST);
}
RECT monitor(POINT p){
    p.x+=desk.left;p.y+=desk.top;
    MONITORINFO mi={sizeof(mi)};
    GetMonitorInfoW(MonitorFromPoint(p,MONITOR_DEFAULTTONEAREST),&mi);
    OffsetRect(&mi.rcMonitor,-desk.left,-desk.top);
    return mi.rcMonitor;
}
struct ToolbarLayout {
    RECT bounds;
    float zoom;
    int pixels(int n)const{return int(n*zoom+0.5f);}
    int hit(POINT p)const{
        if(!PtInRect(&bounds,p))return 0;
        int dx=p.x-bounds.left;
        if(dx<pixels(129))return 1;
        if(dx<pixels(233))return 8; // Save
        if(dx<pixels(353))return 2;
        for(int i=0;i<4;i++)if(dx<pixels(353+52*(i+1)))return 4+i;
        return 3;
    }
};
ToolbarLayout layoutToolbar(RECT r,RECT m,float dpiScale){
    // Fit the entire strip, including both margins, on the selection's monitor.
    constexpr int strip=612,bar=56,margin=13;
    // Keep the zoom stable as the user drags. Limit both rows and their
    // margins to a third of the screen on short, high-DPI displays.
    constexpr int badgeHeight=30,badgeGap=7,rows=2*margin+bar+badgeGap+badgeHeight;
    ToolbarLayout layout{{},std::min({dpiScale,width(m)/float(strip+2*margin),
                                    height(m)/float(3*rows)})};
    int w=layout.pixels(strip),h=layout.pixels(bar);
    int gap=std::min({layout.pixels(margin),(width(m)-w)/2,(height(m)-h)/2});
    int y=r.bottom+gap;
    int rowSpace=h+layout.pixels(badgeGap)+layout.pixels(badgeHeight);
    if(y+h>m.bottom-gap || (y+rowSpace>m.bottom && r.top-m.top>=gap+rowSpace))
        y=r.top-h-gap;
    if(y<m.top+gap)y=r.bottom-gap-h;
    layout.bounds=box(fit(r.right-w,m.left+gap,m.right-gap-w),fit(y,m.top+gap,m.bottom-h-gap),w,h);
    return layout;
}
// Keep the badges on the outside of the toolbar when it sits next to
// the selection. Reserve separate columns if both need the same row.
struct CaptureBadges { RECT size,audio; };
CaptureBadges layoutBadges(RECT r,RECT monitor,RECT sizeMonitor,const ToolbarLayout& bar){
    const auto t=bar.bounds;
    auto px=[&](int n){return bar.pixels(n);};
    int gap=px(7),h=px(30),w=px(142);
    int above=t.top-gap-h,below=t.bottom+gap;
    bool useBelow=t.top>=r.bottom || (t.bottom>r.top && below+h<=monitor.bottom);
    if(below+h>monitor.bottom)useBelow=false;
    if(above<monitor.top)useBelow=true;
    int y=useBelow?below:above;
    RECT size=box(fit(r.left,sizeMonitor.left,sizeMonitor.right-w),r.top-h-gap,w,h);
    RECT overlap;
    if(size.top<sizeMonitor.top || IntersectRect(&overlap,&size,&t))
        size=box(t.left,y,w,h);
    RECT audio=box(t.right-px(184),y,px(184),h);
    RECT padded=size;InflateRect(&padded,gap,gap);
    if(IntersectRect(&overlap,&padded,&audio))size=box(t.left,y,w,h);
    return {size,audio};
}
ToolbarLayout tool(){
    auto r=sel.r;
    return layoutToolbar(r,monitor({r.right-1,r.bottom-1}),scale);
}
RECT extraButton(const ToolbarLayout& t,const CaptureBadges& b,int i){
    auto r=box(t.bounds.left+t.pixels(150+55*i),b.audio.top,t.pixels(51),height(b.audio));
    RECT overlap;
    if(IntersectRect(&overlap,&r,&b.size))return {};
    return r;
}
int action(POINT p){
    if(!sel.valid() || sel.drag!=Selection::Idle)return 0;
    auto t=tool();
    if(int a=t.hit(p))return a;
    auto b=layoutBadges(sel.r,monitor({sel.r.right-1,sel.r.bottom-1}),monitor({sel.r.left,sel.r.top}),t);
    if(PtInRect(&b.audio,p))return 9;
    if(PtInRect(&b.size,p))return 10;
    for(int i=0;i<5;i++){
        auto btn=extraButton(t,b,i);
        if(PtInRect(&btn,p))return 11+i;
    }
    return 0;
}
void rounded(Graphics& g,RECT r,int rad,Color c){
    GraphicsPath b;
    int d=rad*2;
    b.AddArc(r.left,r.top,d,d,180,90);b.AddArc(r.right-d,r.top,d,d,270,90);
    b.AddArc(r.right-d,r.bottom-d,d,d,0,90);b.AddArc(r.left,r.bottom-d,d,d,90,90);
    b.CloseFigure();
    SolidBrush fill(c);g.FillPath(&fill,&b);
}
void label(Graphics& g,RECT r,const wstring& text,Color color,int size=14,bool bold=false,bool mono=false,float zoom=scale){
    const REAL fontSize=REAL(int(size*zoom+0.5f));
    SolidBrush b(color);StringFormat format;
    format.SetAlignment(StringAlignmentCenter);format.SetLineAlignment(StringAlignmentCenter);
    format.SetFormatFlags(StringFormatFlagsNoWrap);
    RectF bounds((REAL)r.left,(REAL)r.top,(REAL)width(r),(REAL)height(r));
    auto draw=[&](const Font& font){
        return font.IsAvailable() && g.DrawString(text.c_str(),-1,&font,bounds,&format,&b)==Ok;
    };
    const auto face=ui::current==ui::English?L"Segoe UI":
        ui::current==ui::Simplified?L"Microsoft YaHei UI":L"Microsoft JhengHei UI";
    if(draw(Font(mono?L"Consolas":face,fontSize,
                 bold?FontStyleBold:FontStyleRegular,UnitPixel)))return;
    if(draw(Font(L"Segoe UI",fontSize,FontStyleRegular,UnitPixel)))return;
    if((mono || bold) && draw(Font(face,fontSize,FontStyleRegular,UnitPixel)))return;
    draw(Font(FontFamily::GenericSansSerif(),fontSize,FontStyleRegular,UnitPixel));
}
void panel(Graphics& g,RECT r,float zoom=scale){
    auto px=[zoom](int n){return int(n*zoom+0.5f);};
    RECT shadow=r;InflateRect(&shadow,px(3),px(3));OffsetRect(&shadow,0,px(2));
    rounded(g,shadow,px(15),Color(42,12,25,31));rounded(g,r,px(12),ink);
}
void toolbar(Graphics& g,const ToolbarLayout& layout){
    auto px=[&](int n){return layout.pixels(n);};
    auto t=layout.bounds;panel(g,t,layout.zoom);
    int x=t.left,y=t.top,hover=layout.hit(sel.p);
    auto tile=[&](int a,int b,int top=7,int h=42){return box(x+px(a),y+px(top),px(b),px(h));};
    rounded(g,tile(7,118),px(9),hover==1?Color(199,235,219):mint);
    if(hover==8)rounded(g,tile(132,98),px(9),Color(59,86,88));
    if(hover==2)rounded(g,tile(236,114),px(9),Color(86,66,65));
    Pen divider(Color(74,93,98),layout.zoom);
    for(int offset:{233,352,561})
        g.DrawLine(&divider,x+px(offset),y+px(17),x+px(offset),y+px(39));
    bool english=ui::current==ui::English;
    const wchar_t* names[]={ui::arrow(),ui::box(),ui::mask(),ui::undo()};
    for(int i=0;i<4;i++){
        RECT btn=tile(355+52*i,48);
        if(hover==i+4 || penMode==i+1)rounded(g,btn,px(8),Color(53,79,82));
        auto color=i==3 && marks.empty()?dim:penMode==i+1?mint:white;
        label(g,tile(355+52*i,48,7,19),i==0?L"↗":i==1?L"□":i==2?L"■":L"Ctrl+Z",color,i==3?10:15,true,false,layout.zoom);
        label(g,tile(355+52*i,48,25,21),names[i],color,english?11:13,true,false,layout.zoom);
    }
    if(hover==3)rounded(g,tile(563,42),px(9),Color(53,79,82));
    Pen camera(ink,2*layout.zoom);
    g.DrawRectangle(&camera,x+px(20),y+px(22),px(18),px(13));
    g.DrawEllipse(&camera,x+px(26),y+px(25),px(6),px(6));
    g.DrawLine(&camera,x+px(26),y+px(19),x+px(32),y+px(19));
    label(g,tile(39,43),ui::snap(),ink,english?13:15,true,false,layout.zoom);
    label(g,tile(78,44),L"Enter",ink,12,false,true,layout.zoom);
    label(g,tile(134,43),ui::saveButton(),white,english?13:15,true,false,layout.zoom);
    label(g,tile(174,55),L"Ctrl+S",dim,12,false,true,layout.zoom);
    SolidBrush dot(red);g.FillEllipse(&dot,x+px(254),y+px(22),px(12),px(12));
    label(g,tile(269,56),ui::record(),white,english?13:15,true,false,layout.zoom);label(g,tile(324,21),L"R",dim,15,false,true,layout.zoom);
    Pen cross(dim,2*layout.zoom);
    g.DrawLine(&cross,x+px(578),y+px(22),x+px(590),y+px(34));
    g.DrawLine(&cross,x+px(578),y+px(34),x+px(590),y+px(22));
}
extern int countdown;
extern bool delayed;
void paintSelection(){
    int w=desktop.w,h=desktop.h;
    BitBlt(canvas.dc,0,0,w,h,desktop.dc,0,0,SRCCOPY);
    Graphics g(canvas.dc);g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    RECT r=sel.r;
    if(sel.valid())g.ExcludeClip(Rect(r.left,r.top,width(r),height(r)));
    SolidBrush shade(Color(106,19,32,39));g.FillRectangle(&shade,0,0,w,h);g.ResetClip();
    if(!sel.valid()){
        auto m=monitor(sel.p);
        int x=(m.left+m.right-px(398))/2,y=m.top+px(37);
        Pen guide(Color(155,184,230,213),1.0f);
        g.DrawLine(&guide,sel.p.x,0,sel.p.x,h);g.DrawLine(&guide,0,sel.p.y,w,sel.p.y);
        panel(g,box(x,y,px(398),px(54)));
        SolidBrush sun(red);
        g.FillEllipse(&sun,x+px(17),y+px(22),px(10),px(10));
        label(g,box(x+px(30),y,px(92),px(54)),L"QuickShot",white,16,true);
        label(g,box(x+px(120),y,px(176),px(54)),ui::select(),white,14);
        label(g,box(x+px(298),y,px(92),px(54)),ui::cancel(),dim,13);
        return;
    }
    drawMarks(g,0,0);
    Pen keyline(Color(140,20,38,44),4*scale);
    g.DrawRectangle(&keyline,r.left-1,r.top-1,width(r)+1,height(r)+1);
    Pen outline(mint,2*scale);
    g.DrawRectangle(&outline,r.left-1,r.top-1,width(r)+1,height(r)+1);
    SolidBrush b(white);
    int s=px(4);
    for(long i:{r.left,(r.left+r.right)/2,r.right})
        for(long j:{r.top,(r.top+r.bottom)/2,r.bottom})
            if(i==r.left || i==r.right || j==r.top || j==r.bottom)
                g.FillEllipse(&b,i-s,j-s,2*s,2*s);
    auto m=monitor({r.left,r.top});
    const bool showTools=sel.drag==Selection::Idle && !drawing;
    auto layout=tool();
    auto badges=layoutBadges(r,monitor({r.right-1,r.bottom-1}),m,layout);
    auto size=badges.size;
    if(!showTools){
        int y=r.top>=m.top+layout.pixels(40)?r.top-layout.pixels(40):r.top+layout.pixels(9);
        size=box(fit(r.left,m.left,m.right-width(size)),y,width(size),height(size));
    }
    rounded(g,size,layout.pixels(7),ink);
    label(g,size,std::to_wstring(width(r))+L" × "+std::to_wstring(height(r))+L" px",mint,14,true,true,layout.zoom);
    if(showTools){
        toolbar(g,layout);
        if(countdown){
            auto center=box((r.left+r.right)/2-px(40),(r.top+r.bottom)/2-px(40),px(80),px(80));
            panel(g,center);label(g,center,std::to_wstring(countdown),mint,34,true);
        }
        const wchar_t* tools[]={ui::current==ui::English?L"Text":L"文字",L"①",ui::current==ui::English?L"Pin":ui::current==ui::Traditional?L"釘選":L"置顶",L"OCR",L"•••"};
        for(int i=0;i<5;i++){
            auto btn=extraButton(layout,badges,i);
            if(IsRectEmpty(&btn))continue;
            bool active=(i<2 && penMode==i+5) || (i==4 && (penMode>=7 || delayed || rec.clicks));
            rounded(g,btn,layout.pixels(7),active?mint:ink);
            label(g,btn,tools[i],active?ink:white,i==1?17:13,true,false,layout.zoom);
        }
        {
            rounded(g,badges.audio,layout.pixels(7),ink);
            label(g,badges.audio,wstring(ui::audioBadge())+audioName(soundMode),mint,13,true,false,layout.zoom);
        }
    }
}
void paintRecording(){
    Graphics g(canvas.dc);g.SetSmoothingMode(SmoothingModeAntiAlias);g.Clear(ink);
    g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    if(!rec.ready && mode==Record){
        label(g,box(0,0,px(190),px(48)),ui::starting(),dim);
        label(g,box(px(190),0,px(82),px(48)),ui::stop(),red,14,true);return;
    }
    bool paused=rec.paused;
    unsigned secs=rec.ms/1000;
    wchar_t timing[32];swprintf_s(timing,L"%02u:%02u:%02u",secs/3600,secs/60%60,secs%60);
    SolidBrush dot(paused?dim:red);
    g.FillEllipse(&dot,px(15),px(19),px(10),px(10));
    label(g,box(px(29),0,px(88),px(31)),timing,white,15,true,true);
    if(rec.minutes>=0)label(g,box(px(9),px(26),px(72),px(18)),L"~"+std::to_wstring(rec.minutes.load())+L" min",dim,11,false,true);
    if(soundMode){
        int level=paused?0:rec.level.exchange(0);
        rounded(g,box(px(82),px(32),px(33),px(6)),px(2),Color(71,92,97));
        SolidBrush meter(level>30000?red:mint);
        g.FillRectangle(&meter,px(82),px(32),px(33)*level/32767,px(6));
    }
    if(mode==Finishing){label(g,box(px(119),0,px(155),px(48)),ui::saving(),dim);return;}
    rounded(g,box(px(122),px(6),px(61),px(36)),px(8),Color(46,65,73));
    label(g,box(px(122),0,px(61),px(48)),paused?ui::resume():ui::pause(),white,ui::current==ui::English?13:14,true);
    rounded(g,box(px(190),px(6),px(82),px(36)),px(8),red);
    label(g,box(px(190),0,px(82),px(48)),ui::stopButton(),ink,14,true);
}
extern int countdown;
void dismiss(){
    KillTimer(wnd,3);countdown=0;
    mode=Ready;drawing=false;sel.drag=Selection::Idle;
    if(GetCapture()==wnd)ReleaseCapture();
    ShowWindow(wnd,SW_HIDE);SetWindowRgn(wnd,nullptr,FALSE);
    SetWindowDisplayAffinity(wnd,WDA_NONE);
    KillTimer(wnd,1); UnregisterHotKey(wnd,PauseId);
    canvas.reset();desktop.reset();
}
#include "extras.h"
#include "screenshot_output.h"
#include "tools.h"
#include "scroll.h"
void begin(){
    // An open dialog disables this window, so the selection would get no input.
    if(mode!=Ready || !IsWindowEnabled(wnd) || strip || ocrWorker.joinable())return;
    try{
        desk=box(GetSystemMetrics(SM_XVIRTUALSCREEN),GetSystemMetrics(SM_YVIRTUALSCREEN),
                 GetSystemMetrics(SM_CXVIRTUALSCREEN),GetSystemMetrics(SM_CYVIRTUALSCREEN));
        desktop.init(width(desk),height(desk));desktop.grab(desk,false);
        canvas.init(width(desk),height(desk));
        POINT p;GetCursorPos(&p);
        sel.init(width(desk),height(desk),{p.x-desk.left,p.y-desk.top});
        screenshotOutput={};
        marks.clear();penMode=0;drawing=false;mode=Select;
        SetWindowPos(wnd,HWND_TOPMOST,desk.left,desk.top,width(desk),height(desk),SWP_SHOWWINDOW);
        scale=GetDpiForWindow(wnd)/96.f;
        SetForegroundWindow(wnd);SetFocus(wnd);InvalidateRect(wnd,nullptr,FALSE);
    }catch(...){dismiss();warn(ui::noDesktop());}
}
// Create exclusively: two saves can have the same system clock timestamp.
wstring saveNewPng(const Surface& shot,const fs::path& path){
    const auto base=path.parent_path()/path.stem();
    for(int i=0;i<1000;++i){
        auto name=i?base.wstring()+L"_"+std::to_wstring(i)+L".png":path.wstring();
        ComPtr<IStream> stream;
        HRESULT hr=SHCreateStreamOnFileEx(name.c_str(),STGM_READWRITE|STGM_SHARE_EXCLUSIVE|STGM_FAILIFTHERE,
                                          FILE_ATTRIBUTE_NORMAL,TRUE,nullptr,&stream);
        if(FAILED(hr)){
            if(hr==STG_E_FILEALREADYEXISTS || hr==HRESULT_FROM_WIN32(ERROR_FILE_EXISTS) ||
               hr==HRESULT_FROM_WIN32(ERROR_ALREADY_EXISTS))continue;
            throw hr;
        }
        try{
            const CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
            Bitmap b(shot.w,shot.h,shot.w*4,PixelFormat32bppRGB,shot.pixels);
            if(b.Save(stream.Get(),&png,nullptr)!=Ok)throw E_FAIL;
            check(stream->Commit(STGC_DEFAULT));
        }catch(...){
            stream.Reset();
            DeleteFileW(name.c_str());
            throw;
        }
        return name;
    }
    throw STG_E_FILEALREADYEXISTS;
}
bool savePng(const std::shared_ptr<Surface>& shot){
    try{
        auto name=saveNewPng(*shot,filename(false));
        lastFile=name;
        notify(ui::saved(),name);
        return true;
    }catch(...){warn(ui::saveFailed());return false;}
}
void saveLast(){
    if(mode!=Ready || !pending)return;
    if(GetClipboardOwner()!=wnd){pending.reset();return;}
    auto shot=pending;
    if(savePng(shot) && pending==shot)pending.reset();
}
void picture(Output output){
    if(mode!=Select || !sel.valid())return;
    try{
        auto shot=std::make_shared<Surface>();
        shot->crop(desktop,sel.r);
        if(!marks.empty()){
            Graphics g(shot->dc);g.SetSmoothingMode(SmoothingModeAntiAlias);
            drawMarks(g,-sel.r.left,-sel.r.top);
        }
        GdiFlush();
        if(output==Output::OCR){startOcr(shot);return;}
        if(output==Output::Pin){
            if(pinShot(shot)){remember();dismiss();}else warn(ui::noArea());
            return;
        }
        shot=screenshotOutput.render(shot);
        if(output==Output::File){
            if(savePng(shot)){remember();dismiss();}
            return;
        }
        // Never fall back to writing a file. Keep the selection on failure.
        if(!shot->copy(wnd)){warn(ui::clipboardBusy());return;}
        pending=std::move(shot);remember();
        dismiss();
        notify(ui::copied(),ui::pasteHint());
    }catch(...){warn(ui::noArea());}
}
void record(bool afterDelay=false){
    if(mode!=Select || !sel.valid())return;
    if(!marks.empty()){
        if(MessageBoxW(wnd,tr(L"Clear all marks and record live without redactions?",L"清除全部標記並錄影？影片不會有遮罩。",L"清除全部标记并录像？视频不会有遮罩。"),L"QuickShot",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2|MB_TOPMOST)!=IDYES)return;
        marks.clear();penMode=0;InvalidateRect(wnd,nullptr,FALSE);
    }
    RECT area=sel.r;int w=width(area),h=height(area);
    if(w<32 || h<32 || w>4096 || h>4096 || 1LL*((w+1)&~1)*((h+1)&~1)>4096LL*2160){
        warn(ui::areaLimit());return;
    }
    auto m=monitor({area.right-1,area.bottom-1});
    OffsetRect(&m,desk.left,desk.top);OffsetRect(&area,desk.left,desk.top);
    try{
        auto name=filename(true);
        auto dir=fs::path(name).parent_path().wstring();
        if(FAILED(verifyDirectory(dir))){
            if(MessageBoxW(wnd,(dir+L"\n"+tr(L"Cannot write here. Choose another folder?",L"無法寫入。要重新選擇資料夾嗎？",L"无法写入。要重新选择文件夹吗？")).c_str(),L"QuickShot",MB_YESNO|MB_TOPMOST)!=IDYES)return;
            chooseCaptureDirectory();return;
        }
        if(Recording::almostFull(name)){warn(ui::diskLow());return;}
        if(delayed && !afterDelay){
            if(!SetTimer(wnd,3,100,nullptr)){warn(ui::initFailed());return;}
            countdown=3;deadline=GetTickCount64()+3000;InvalidateRect(wnd,nullptr,FALSE);return;
        }
        remember();dismiss();rec.level=0;rec.minutes=-1;
        int tw=px(279),th=px(48),gap=px(10);
        int x=fit(area.right-tw,m.left+gap,m.right-gap-tw), y=area.bottom+gap;
        if(y+th>m.bottom)y=area.top-gap-th;
        if(y<m.top){
            y=m.top+gap;
            if(area.right+gap+tw<=m.right)x=area.right+gap;
            else if(area.left-gap-tw>=m.left)x=area.left-gap-tw;
        }
        canvas.init(tw,th);
        rec.ready=false;mode=Record;
        SetWindowPos(wnd,HWND_TOPMOST,x,y,tw,th,SWP_NOACTIVATE);
        HRGN region=CreateRoundRectRgn(0,0,tw+1,th+1,px(22),px(22));
        if(!SetWindowRgn(wnd,region,FALSE)) DeleteObject(region);
        BOOL excluded=SetWindowDisplayAffinity(wnd,0x11); // WDA_EXCLUDEFROMCAPTURE
        RECT ctl=box(x,y,tw,th),common;
        if(excluded || !IntersectRect(&common,&ctl,&area)){
            ShowWindow(wnd,SW_SHOWNOACTIVATE);InvalidateRect(wnd,nullptr,FALSE);UpdateWindow(wnd);
        }else notify(ui::recording(),ui::stopHint()+key);
        pauseKey=RegisterHotKey(wnd,PauseId,MOD_ALT|MOD_NOREPEAT,'P')!=FALSE;
        if(!pauseKey)notify(ui::pauseBusy(),ui::pauseHint());
        SetTimer(wnd,1,200,nullptr);
        rec.start(wnd,area,name,withCursor,soundMode);
    }catch(...){if(mode!=Select)dismiss();warn(ui::initFailed());}
}
void pauseRec(){
    if(mode==Record && rec.ready){rec.paused=!rec.paused;InvalidateRect(wnd,nullptr,FALSE);}
}
void stop(){
    if(mode!=Record)return;
    mode=Finishing;rec.stop=true;InvalidateRect(wnd,nullptr,FALSE);
}
void trigger(){
    if(!IsWindowEnabled(wnd) || ocrWorker.joinable())return;
    if(mode==Ready && strip)scrollStep(false);
    else if(mode==Ready)begin();
    else if(mode==Select)dismiss();
    else if(mode==Record)stop();
}
bool applyPreference(int id,bool persist=true){
    if(mode!=Ready)return false;
    if(id>=300 && id<300+ui::Count){
        auto lang=ui::Language(id-300);
        if(persist && !ui::save(lang))return false;
        ui::current=lang;
        if(binding<0)key=ui::trayHint();
        return true;
    }
    if(id>=100 && id<104){soundMode=id-100;return true;}
    if(id>=200 && id<205){
        if(!bindKey(id-200))return false;
        preferred=id-200;
        if(persist)saveKey();
        return true;
    }
    return false;
}
void menu(){
    HMENU list=CreatePopupMenu();
    if(mode==Record){
        AppendMenuW(list,MF_STRING,1,(ui::stopSave()+key).c_str());
        AppendMenuW(list,MF_STRING,2,rec.paused?ui::resumeRec():ui::pauseRec());
    }else if(mode!=Finishing)
        AppendMenuW(list,MF_STRING,1,((mode==Ready?ui::captureArea():ui::cancelArea())+key).c_str());
    AppendMenuW(list,MF_SEPARATOR,0,nullptr);
    if(mode==Ready && pending && GetClipboardOwner()==wnd)
        AppendMenuW(list,MF_STRING,8,ui::saveLast());
    AppendMenuW(list,MF_STRING|(mode==Ready?0:MF_GRAYED),9,ui::chooseFolder());
    if(!lastFile.empty()){
        AppendMenuW(list,MF_STRING,21,tr(L"Open last file",L"開啟上次儲存的檔案",L"打开上次保存的文件"));
        AppendMenuW(list,MF_STRING,22,tr(L"Show in folder",L"在資料夾中顯示",L"在文件夹中显示"));
    }
    if(strip)AppendMenuW(list,MF_STRING,23,tr(L"Discard scroll capture",L"捨棄長截圖",L"丢弃长截图"));
    AppendMenuW(list,MF_STRING,3,ui::openPictures());
    AppendMenuW(list,MF_STRING,4,ui::openVideos());
    AppendMenuW(list,MF_STRING|(withCursor?MF_CHECKED:0)|(mode==Ready?0:MF_GRAYED),5,ui::showCursor());
    AppendMenuW(list,MF_SEPARATOR,0,nullptr);
    HMENU audioMenu=CreatePopupMenu(),keys=CreatePopupMenu();
    for(int i=0;i<4;i++)AppendMenuW(audioMenu,MF_STRING|(soundMode==i?MF_CHECKED:0),100+i,audioName(i));
    for(int i=0;i<5;i++)AppendMenuW(keys,MF_STRING|(preferred==i?MF_CHECKED:0),200+i,choices[i].name);
    UINT flags=MF_POPUP|(mode==Ready?0:MF_GRAYED);
    AppendMenuW(list,flags,(UINT_PTR)audioMenu,(wstring(ui::audioMenu())+audioName(soundMode)).c_str());
    AppendMenuW(list,flags,(UINT_PTR)keys,(ui::keyMenu()+key).c_str());
    HMENU languages=CreatePopupMenu();
    for(int i=0;i<ui::Count;i++)
        AppendMenuW(languages,MF_STRING|(ui::current==i?MF_CHECKED:0),300+i,ui::names[i]);
    AppendMenuW(list,flags,(UINT_PTR)languages,ui::language());
    AppendMenuW(list,MF_STRING,6,ui::help());
    AppendMenuW(list,MF_STRING,7,ui::exit());
    POINT pt;GetCursorPos(&pt);SetForegroundWindow(wnd);
    int id=TrackPopupMenu(list,TPM_RETURNCMD|TPM_RIGHTBUTTON,pt.x,pt.y,0,wnd,nullptr);
    DestroyMenu(list);PostMessageW(wnd,WM_NULL,0,0);
    if(id==1)trigger();
    else if(id==2)pauseRec();
    else if(id==21)ShellExecuteW(wnd,L"open",lastFile.c_str(),nullptr,nullptr,SW_SHOW);
    else if(id==22){
        auto pidl=ILCreateFromPathW(lastFile.c_str());
        if(pidl){SHOpenFolderAndSelectItems(pidl,0,nullptr,0);ILFree(pidl);}
    }
    else if(id==23)strip.reset();
    else if(id==8)saveLast();
    else if(id==9 && mode==Ready)chooseCaptureDirectory();
    else if(id==3 || id==4){
        try{ShellExecuteW(nullptr,L"open",folder(id==4).c_str(),nullptr,nullptr,SW_SHOW);}
        catch(...){warn(ui::folderError());}
    }else if(id==5)withCursor=!withCursor;
    else if(id>=300 && id<300+ui::Count){
        if(applyPreference(id)){
            if(binding<0){
                wcsncpy_s(tray.szTip,(L"QuickShot   "+key).c_str(),_TRUNCATE);
                tray.uFlags=NIF_TIP;Shell_NotifyIconW(NIM_MODIFY,&tray);
            }
            notify(ui::language(),ui::names[ui::current]);
        }else if(mode==Ready)warn(ui::preferenceError());
    }
    else if((id>=100 && id<104)||(id>=200 && id<205)){
        if(applyPreference(id)){
            if(id>=200)notify(ui::keyChanged(),key);
            else notify(ui::audioChanged(),audioName(soundMode));
        }else if(mode==Ready)warn(ui::keyBusy()+key);
    }
    else if(id==6)MessageBoxW(wnd,(ui::helpTitle()+key+
        ui::helpText()+tr(L"\nF2  Previous area   W  Window   D  Size\nT  Text   N  Number   Del  Clear   M  More\nP  Pin   O  OCR   L  Scroll capture",
        L"\nF2  上次選區   W  視窗   D  尺寸\nT  文字   N  編號   Del  清除   M  更多\nP  釘選   O  文字辨識   L  長截圖",
        L"\nF2  上次选区   W  窗口   D  尺寸\nT  文字   N  编号   Del  清除   M  更多\nP  置顶   O  文字识别   L  长截图")).c_str(),L"QuickShot",MB_OK|MB_TOPMOST);
    else if(id==7){quit=true;SendMessageW(wnd,WM_CLOSE,0,0);}
}
LRESULT CALLBACK procedure(HWND h,UINT msg,WPARAM wp,LPARAM lp){
    POINT pt={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
    if(msg==taskbar && taskbar){addIcon();return 0;}
    if(mode==Select && (countdown || ocrWorker.joinable()) &&
       (msg==WM_LBUTTONDOWN || msg==WM_RBUTTONDOWN || msg==WM_KEYDOWN)){
        if(countdown && (msg==WM_RBUTTONDOWN || (msg==WM_KEYDOWN && wp==VK_ESCAPE))){
            countdown=0;KillTimer(h,3);InvalidateRect(h,nullptr,FALSE);
        }
        return 0;
    }
    switch(msg){
    case OcrDone:finishOcr();return 0;
    // Chinese input methods would turn the R shortcut into VK_PROCESSKEY.
    case WM_CREATE:ImmAssociateContext(h,nullptr);return 0;
    // Windows may end the process when this returns, so finish the MP4 first.
    case WM_ENDSESSION:
        if(wp && (mode==Record || mode==Finishing)){mode=Finishing;rec.join();}
        return 0;
    case WM_DESTROYCLIPBOARD:pending.reset();return 0;
    case WM_ERASEBKGND:return 1;
    case WM_PAINT:{
        PAINTSTRUCT ps;auto dc=BeginPaint(h,&ps);
        if(canvas.dc && mode!=Ready){
            if(mode==Select)paintSelection();else paintRecording();
            BitBlt(dc,0,0,canvas.w,canvas.h,canvas.dc,0,0,SRCCOPY);
        }
        EndPaint(h,&ps);return 0;}
    case WM_HOTKEY:if(binding>=0 && wp==WPARAM(10+binding))trigger();else if(wp==PauseId)pauseRec();return 0;
    case ShowShot:if(mode==Ready)begin();return 0;
    case Tray:
        if(lp==WM_RBUTTONUP)menu();
        else if(lp==WM_LBUTTONUP)trigger();
        return 0;
    case WM_DISPLAYCHANGE:strip.reset();if(mode==Select)dismiss();else if(mode==Record){rec.early=true;stop();}return 0;
    case WM_TIMER:
        if(wp==3 && countdown && mode==Select){
            auto now=GetTickCount64();
            if(now>=deadline){KillTimer(h,3);countdown=0;record(true);}
            else{countdown=int((deadline-now+999)/1000);InvalidateRect(h,nullptr,FALSE);}
            return 0;
        }
        if(wp==2 && mode==Ready && binding!=preferred && bindKey(preferred))notify(ui::restored(),key);
        if(wp==1 && mode==Record)InvalidateRect(h,nullptr,FALSE);return 0;
    case Done:{
        rec.join();dismiss();
        if(SUCCEEDED((HRESULT)wp))lastFile=rec.result;
        if((HRESULT)wp==E_ABORT){notify(ui::canceled(),ui::noFrames());}
        else if(FAILED((HRESULT)wp)){
            wchar_t error[250];swprintf_s(error,ui::failed(),(unsigned)wp);
            wstring msgText=error,part=rec.result+L".part.mp4";
            if(rec.videoInputUnsupported)
                msgText=ui::inputError();
            if(GetFileAttributesW(part.c_str())!=INVALID_FILE_ATTRIBUTES)
                msgText+=ui::partial()+part;
            warn(msgText);
        }else if(rec.early)notify(ui::stoppedEarly(),(Recording::almostFull(rec.result)?ui::diskLow()+wstring(L"\n"):wstring())+rec.result);
        else{
            unsigned lost=rec.dropped.load();
            notify(lost?ui::lostFrames():ui::videoSaved(),
                   lost?ui::skippedPrefix()+std::to_wstring(lost)+ui::skippedSuffix()+rec.result:rec.result);
        }
        if(quit)DestroyWindow(h);return 0;}
    case WM_SETCURSOR:
        if(mode==Select){
            if(ocrWorker.joinable()){SetCursor(LoadCursorW(nullptr,IDC_WAIT));return TRUE;}
            int hit=sel.drag==Selection::Idle?sel.hit(sel.p,px(6)):sel.drag;
            LPCWSTR c=IDC_CROSS;
            if(action(sel.p))c=IDC_HAND;
            else if(penMode)c=IDC_CROSS;
            else if(hit==Selection::Move)c=IDC_SIZEALL;
            else if(hit==1 || hit==4)c=IDC_SIZEWE;
            else if(hit==2 || hit==8)c=IDC_SIZENS;
            else if(hit==3 || hit==12)c=IDC_SIZENWSE;
            else if(hit==6 || hit==9)c=IDC_SIZENESW;
            SetCursor(LoadCursorW(nullptr,c));return TRUE;
        }
        break;
    case WM_LBUTTONDOWN:
        if(mode==Select){
            int act=action(pt);
            if(act==1)picture(Output::Clipboard);
            else if(act==8)picture(Output::File);
            else if(act==2)record();else if(act==3)dismiss();
            else if(act==9)chooseAudio();
            else if(act==10)exactSize();
            else if(act==11 || act==12)editTool(act-6);
            else if(act==13)picture(Output::Pin);
            else if(act==14)picture(Output::OCR);
            else if(act==15)moreTools();
            else if(act>=4)editTool(act-3);
            else if((penMode==5 || penMode==6) && PtInRect(&sel.r,pt))placeLabel(pt);
            else if(penMode && PtInRect(&sel.r,pt)){
                marks.push_back({penMode,pt,pt,tint,stroke});drawing=true;SetCapture(h);InvalidateRect(h,nullptr,FALSE);
            }
            else{if(sel.hit(pt,px(6))==Selection::New){marks.clear();penMode=0;}sel.begin(pt,px(6));SetCapture(h);InvalidateRect(h,nullptr,FALSE);}
            InvalidateRect(h,nullptr,FALSE);
        }else if(mode==Record){
            if(pt.x>=px(190))stop();else if(pt.x>=px(122))pauseRec();
            else SendMessageW(h,WM_NCLBUTTONDOWN,HTCAPTION,0);
        }
        return 0;
    case WM_MOUSEMOVE:
        if(mode==Select && drawing){marks.back().b=pt;InvalidateRect(h,nullptr,FALSE);return 0;}
        if(mode==Select){int prev=action(sel.p);sel.update(pt);
            if(!sel.valid() || sel.drag!=Selection::Idle || prev!=action(pt))InvalidateRect(h,nullptr,FALSE);}
        return 0;
    case WM_LBUTTONUP:
        if(mode==Select && drawing){marks.back().b=pt;endPen();
            // A click leaves nothing useful, but would still block recording.
            if(marks.back().a.x==pt.x && marks.back().a.y==pt.y)marks.pop_back();
            InvalidateRect(h,nullptr,FALSE);return 0;}
        if(mode==Select && sel.drag!=Selection::Idle){
            sel.end(pt);ReleaseCapture();InvalidateRect(h,nullptr,FALSE);}
        return 0;
    case WM_CAPTURECHANGED:if(mode==Select){drawing=false;sel.drag=Selection::Idle;}return 0;
    case WM_RBUTTONDOWN:if(mode==Select)dismiss();return 0;
    case WM_KEYDOWN:
        if(mode!=Select)break;
        if(wp==VK_ESCAPE){dismiss();return 0;}
        if(sel.drag!=Selection::Idle || drawing)return 0;
        if(wp=='Z' && GetKeyState(VK_CONTROL)<0)editTool(4);
        else if(wp==VK_RETURN)picture(GetKeyState(VK_SHIFT)<0?Output::File:Output::Clipboard);
        else if(wp=='S' && GetKeyState(VK_CONTROL)<0)picture(Output::File);
        else if(wp=='C' && GetKeyState(VK_CONTROL)<0)picture(Output::Clipboard);
        else if(wp==VK_F2)recall();
        else if(wp=='W')fitWindow();
        else if(wp==VK_DELETE){marks.clear();penMode=0;}
        else if(wp=='T')editTool(5);
        else if(wp=='N')editTool(6);
        else if(wp=='P')picture(Output::Pin);
        else if(wp=='O')picture(Output::OCR);
        else if(wp=='M' && sel.valid())moreTools();
        else if(wp=='D' && sel.valid())exactSize();
        else if(wp=='L' && sel.valid())scrollStep(true);
        else if(wp=='R')record();
        else if(wp=='A' && GetKeyState(VK_CONTROL)<0)sel.r=monitor(sel.p);
        else if(sel.valid()){
            int step=GetKeyState(VK_SHIFT)<0?10:1;
            sel.shift(((wp==VK_RIGHT)-(wp==VK_LEFT))*step,((wp==VK_DOWN)-(wp==VK_UP))*step);
        }
        InvalidateRect(h,nullptr,FALSE);return 0;
    case WM_CLOSE:
        if(mode==Select && !quit){dismiss();return 0;}
        if(mode==Record || mode==Finishing){quit=true;stop();return 0;}
        DestroyWindow(h);return 0;
    case WM_DESTROY:
        if(ocrWorker.joinable())ocrWorker.join();
        pending.reset();strip.reset();rec.join();if(binding>=0)UnregisterHotKey(h,10+binding);UnregisterHotKey(h,PauseId);
        Shell_NotifyIconW(NIM_DELETE,&tray);PostQuitMessage(0);return 0;
    }
    return DefWindowProcW(h,msg,wp,lp);
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR args,int){
    HANDLE lock=CreateMutexW(nullptr,FALSE,L"Local\\QuickShot.Client.1");
    if(lock && GetLastError()==ERROR_ALREADY_EXISTS){
        auto prior=FindWindowW(ClassName,nullptr);
        if(prior && !wcsstr(args,L"/startup"))PostMessageW(prior,ShowShot,0,0);
        return 0;
    }
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    GdiplusStartupInput input;ULONG_PTR token;
    if(GdiplusStartup(&token,&input,nullptr)!=Ok)return 1;
    WNDCLASSW wc={};wc.lpfnWndProc=procedure;wc.hInstance=instance;
    wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.lpszClassName=ClassName;
    RegisterClassW(&wc);
    wnd=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,ClassName,L"QuickShot",WS_POPUP,
        0,0,1,1,nullptr,nullptr,instance,nullptr);
    if(!wnd)return 1;
    taskbar=RegisterWindowMessageW(L"TaskbarCreated");
    ui::current=ui::load();loadCaptureDirectory();
    setupKey();addIcon();
    if(binding!=preferred)notify(ui::fallback(),wstring(choices[preferred].name)+ui::busyPrefix()+key+ui::busySuffix());
    else if(!wcsstr(args,L"/startup"))notify(ui::ready(),key+ui::readyHint());
    MSG msg;
    while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}
    GdiplusShutdown(token);CoUninitialize();if(lock)CloseHandle(lock);return 0;
}


