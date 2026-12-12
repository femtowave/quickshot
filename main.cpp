#include "selection.h"
#include <shellapi.h>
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
Recording rec;
enum Mode {Ready,Select,Record,Finishing};
Mode mode=Ready;
bool quit=false,withCursor=true;
wstring key;
float scale=1;
int px(int n){return int(n*scale+0.5f);}
const Color mint(87,235,205),white(248,251,255),dim(181,200,219),ink(14,28,43),red(255,93,104);


int soundMode=0, binding=-1, preferred=0;
bool pauseKey=false;
struct Shortcut {UINT mod,vk;const wchar_t* name;};
const Shortcut choices[]={
    {MOD_ALT,'S',L"Alt + S"},
    {MOD_CONTROL|MOD_ALT,'S',L"Ctrl + Alt + S"},
    {MOD_ALT|MOD_SHIFT,'S',L"Alt + Shift + S"},
    {MOD_CONTROL|MOD_ALT,'Q',L"Ctrl + Alt + Q"},
    {0,VK_F8,L"F8"}};
const wchar_t* audioNames[]={L"無聲",L"電腦聲音",L"麥克風",L"電腦＋麥克風"};
const wchar_t* prefKey=L"Software\\QuickShot";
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
    if(!bindKey(preferred) && !bindKey(1) && !bindKey(2) && !bindKey(3))key=L"點選系統匣圖示";
    SetTimer(wnd,2,4000,nullptr);
}

struct Mark {int kind;POINT a,b;};
std::vector<Mark> marks;
int penMode=0;
bool drawing=false;
void drawMarks(Graphics& g,int dx,int dy){
    auto st=g.Save();
    g.TranslateTransform((REAL)dx,(REAL)dy);
    g.SetClip(Rect(sel.r.left,sel.r.top,width(sel.r),height(sel.r)));
    Pen line(Color(255,83,63),3*scale);
    Pen arrow(Color(255,83,63),4*scale);
    AdjustableArrowCap cap(4,5,true);
    arrow.SetCustomEndCap(&cap);
    SolidBrush black(Color(12,17,23));
    for(auto &a:marks){
        int x=std::min(a.a.x,a.b.x),y=std::min(a.a.y,a.b.y);
        int w=abs(a.a.x-a.b.x),h=abs(a.a.y-a.b.y);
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

wstring folder(bool movie){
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
    return folder(movie)+s;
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
        if(dx<pixels(249))return 2;
        for(int i=0;i<4;i++)if(dx<pixels(249+52*(i+1)))return 4+i;
        return 3;
    }
};
ToolbarLayout layoutToolbar(RECT r,RECT m,float dpiScale){
    // Fit the entire strip, including both margins, on the selection's monitor.
    constexpr int strip=508,bar=56,margin=13;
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
int action(POINT p){
    if(!sel.valid() || sel.drag!=Selection::Idle)return 0;
    return tool().hit(p);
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
    if(draw(Font(mono?L"Consolas":L"Microsoft JhengHei UI",fontSize,
                 bold?FontStyleBold:FontStyleRegular,UnitPixel)))return;
    if(draw(Font(L"Segoe UI",fontSize,FontStyleRegular,UnitPixel)))return;
    if((mono || bold) && draw(Font(L"Microsoft JhengHei UI",fontSize,FontStyleRegular,UnitPixel)))return;
    draw(Font(FontFamily::GenericSansSerif(),fontSize,FontStyleRegular,UnitPixel));
}
void panel(Graphics& g,RECT r,float zoom=scale){
    auto px=[zoom](int n){return int(n*zoom+0.5f);};
    RECT shadow=r;InflateRect(&shadow,px(3),px(3));OffsetRect(&shadow,0,px(2));
    rounded(g,shadow,px(17),Color(60,0,0,0));rounded(g,r,px(14),ink);
}
void toolbar(Graphics& g,const ToolbarLayout& layout){
    auto px=[&](int n){return layout.pixels(n);};
    auto t=layout.bounds;panel(g,t,layout.zoom);
    int x=t.left,y=t.top,hover=layout.hit(sel.p);
    auto tile=[&](int a,int b,int top=7,int h=42){return box(x+px(a),y+px(top),px(b),px(h));};
    rounded(g,tile(7,118),px(9),hover==1?Color(158,255,233):mint);
    rounded(g,tile(132,114),px(9),hover==2?Color(70,71,88):Color(37,53,71));
    const wchar_t* names[]={L"箭頭",L"方框",L"遮蓋",L"復原"};
    for(int i=0;i<4;i++){
        RECT btn=tile(251+52*i,48);
        if(hover==i+4 || penMode==i+1)rounded(g,btn,px(8),Color(46,69,88));
        label(g,btn,names[i],penMode==i+1?mint:white,14,true,false,layout.zoom);
    }
    if(hover==3)rounded(g,tile(459,42),px(9),Color(52,68,84));
    Pen camera(ink,2*layout.zoom);
    g.DrawRectangle(&camera,x+px(20),y+px(22),px(18),px(13));
    g.DrawEllipse(&camera,x+px(26),y+px(25),px(6),px(6));
    g.DrawLine(&camera,x+px(26),y+px(19),x+px(32),y+px(19));
    label(g,tile(40,42),L"截圖",ink,15,true,false,layout.zoom);
    label(g,tile(78,44),L"Enter",ink,12,false,true,layout.zoom);
    SolidBrush dot(red);g.FillEllipse(&dot,x+px(149),y+px(21),px(14),px(14));
    label(g,tile(169,46),L"錄影",white,15,true,false,layout.zoom);label(g,tile(212,22),L"R",dim,15,false,true,layout.zoom);
    Pen cross(dim,2*layout.zoom);
    g.DrawLine(&cross,x+px(474),y+px(22),x+px(486),y+px(34));
    g.DrawLine(&cross,x+px(474),y+px(34),x+px(486),y+px(22));
}
void paintSelection(){
    int w=desktop.w,h=desktop.h;
    BitBlt(canvas.dc,0,0,w,h,desktop.dc,0,0,SRCCOPY);
    Graphics g(canvas.dc);g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    RECT r=sel.r;
    if(sel.valid())g.ExcludeClip(Rect(r.left,r.top,width(r),height(r)));
    SolidBrush shade(Color(119,3,12,22));g.FillRectangle(&shade,0,0,w,h);g.ResetClip();
    if(!sel.valid()){
        auto m=monitor(sel.p);
        int x=(m.left+m.right-px(398))/2,y=m.top+px(37);
        panel(g,box(x,y,px(398),px(54)));
        label(g,box(x+px(12),y,px(105),px(54)),L"QuickShot",mint,17,true);
        label(g,box(x+px(120),y,px(176),px(54)),L"拖曳框選截圖或錄影範圍",white,14);
        label(g,box(x+px(298),y,px(92),px(54)),L"Esc 取消",dim,13);
        Pen guide(Color(130,132,252,228),1.0f);
        g.DrawLine(&guide,sel.p.x,0,sel.p.x,h);g.DrawLine(&guide,0,sel.p.y,w,sel.p.y);
        return;
    }
    drawMarks(g,0,0);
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
        if(soundMode){
            rounded(g,badges.audio,layout.pixels(7),ink);
            label(g,badges.audio,wstring(L"錄音  /  ")+audioNames[soundMode],mint,13,true,false,layout.zoom);
        }
    }
}
void paintRecording(){
    Graphics g(canvas.dc);g.SetSmoothingMode(SmoothingModeAntiAlias);g.Clear(ink);
    g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    if(!rec.ready && mode==Record){
        label(g,box(0,0,px(190),px(48)),L"正在啟動錄影…",dim);
        label(g,box(px(190),0,px(82),px(48)),L"停止",red,14,true);return;
    }
    bool paused=rec.paused;
    unsigned secs=rec.ms/1000;
    wchar_t timing[32];swprintf_s(timing,L"%02u:%02u:%02u",secs/3600,secs/60%60,secs%60);
    SolidBrush dot(paused?dim:red);
    g.FillEllipse(&dot,px(15),px(19),px(10),px(10));
    label(g,box(px(29),0,px(88),px(48)),timing,white,16,true,true);
    if(mode==Finishing){label(g,box(px(119),0,px(155),px(48)),L"正在儲存 MP4…",dim);return;}
    rounded(g,box(px(122),px(6),px(61),px(36)),px(8),Color(42,61,79));
    label(g,box(px(122),0,px(61),px(48)),paused?L"繼續":L"暫停",white,14,true);
    rounded(g,box(px(190),px(6),px(82),px(36)),px(8),red);
    label(g,box(px(190),0,px(82),px(48)),L"■  停止",ink,14,true);
}
void dismiss(){
    mode=Ready;
    if(GetCapture()==wnd)ReleaseCapture();
    ShowWindow(wnd,SW_HIDE);SetWindowRgn(wnd,nullptr,FALSE);
    SetWindowDisplayAffinity(wnd,WDA_NONE);
    KillTimer(wnd,1); UnregisterHotKey(wnd,PauseId);
    canvas.reset();desktop.reset();
}
void begin(){
    if(mode!=Ready)return;
    try{
        desk=box(GetSystemMetrics(SM_XVIRTUALSCREEN),GetSystemMetrics(SM_YVIRTUALSCREEN),
                 GetSystemMetrics(SM_CXVIRTUALSCREEN),GetSystemMetrics(SM_CYVIRTUALSCREEN));
        desktop.init(width(desk),height(desk));desktop.grab(desk,false);
        canvas.init(width(desk),height(desk));
        POINT p;GetCursorPos(&p);
        sel.init(width(desk),height(desk),{p.x-desk.left,p.y-desk.top});
        marks.clear();penMode=0;drawing=false;mode=Select;
        SetWindowPos(wnd,HWND_TOPMOST,desk.left,desk.top,width(desk),height(desk),SWP_SHOWWINDOW);
        scale=GetDpiForWindow(wnd)/96.f;
        SetForegroundWindow(wnd);SetFocus(wnd);InvalidateRect(wnd,nullptr,FALSE);
    }catch(...){dismiss();warn(L"無法擷取桌面。請確認螢幕已解鎖，並有足夠的記憶體。");}
}
void picture(bool toClipboard=true){
    if(mode!=Select || !sel.valid())return;
    try{
        Surface shot;shot.crop(desktop,sel.r);
        if(!marks.empty()){
            Graphics g(shot.dc);g.SetSmoothingMode(SmoothingModeAntiAlias);
            drawMarks(g,-sel.r.left,-sel.r.top);
        }
        GdiFlush();dismiss();
        bool copied=toClipboard && shot.copy(wnd);
        try{
            wstring name=filename(false);
            shot.save(name);
            notify(copied?L"截圖已複製並儲存":toClipboard?L"已儲存 PNG，剪貼簿忙碌中":L"截圖已儲存",name);
        }catch(...){warn(copied?L"截圖已複製，但無法儲存 PNG。請檢查圖片資料夾。":L"無法複製或儲存截圖，請檢查剪貼簿與圖片資料夾。");}
    }catch(...){dismiss();warn(L"無法擷取此區域。");}
}
void record(){
    if(mode!=Select || !sel.valid())return;
    if(!marks.empty()){warn(L"標記和遮蓋只適用於截圖。為避免錄出原始畫面，請先復原全部標記再錄影。");return;}
    RECT area=sel.r;int w=width(area),h=height(area);
    if(w<32 || h<32 || w>4096 || h>4096 || 1LL*((w+1)&~1)*((h+1)&~1)>4096LL*2160){
        warn(L"錄影範圍最小 32 × 32，單邊上限 4096 像素，總像素上限 4096 × 2160。請調整範圍。");return;
    }
    auto m=monitor({area.right-1,area.bottom-1});
    OffsetRect(&m,desk.left,desk.top);OffsetRect(&area,desk.left,desk.top);
    dismiss();
    try{
        auto name=filename(true);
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
        }else notify(L"正在錄影",L"從系統匣停止錄影，或按 "+key);
        pauseKey=RegisterHotKey(wnd,PauseId,MOD_ALT|MOD_NOREPEAT,'P')!=FALSE;
        if(!pauseKey)notify(L"Alt + P 已被占用",L"請用控制列或系統匣暫停。");
        SetTimer(wnd,1,200,nullptr);
        rec.start(wnd,area,name,withCursor,soundMode);
    }catch(...){dismiss();warn(L"錄影初始化失敗，請檢查影片資料夾。");}
}
void pauseRec(){
    if(mode==Record && rec.ready){rec.paused=!rec.paused;InvalidateRect(wnd,nullptr,FALSE);}
}
void stop(){
    if(mode!=Record)return;
    mode=Finishing;rec.stop=true;InvalidateRect(wnd,nullptr,FALSE);
}
void trigger(){
    if(mode==Ready)begin();
    else if(mode==Select)dismiss();
    else if(mode==Record)stop();
}
bool applyPreference(int id,bool persist=true){
    if(mode!=Ready)return false;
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
        AppendMenuW(list,MF_STRING,1,(L"停止並儲存\t"+key).c_str());
        AppendMenuW(list,MF_STRING,2,rec.paused?L"繼續錄影":L"暫停錄影");
    }else if(mode!=Finishing)
        AppendMenuW(list,MF_STRING,1,((mode==Ready?L"框選截圖或錄影\t":L"取消框選\t")+key).c_str());
    AppendMenuW(list,MF_SEPARATOR,0,nullptr);
    AppendMenuW(list,MF_STRING,3,L"開啟截圖資料夾");
    AppendMenuW(list,MF_STRING,4,L"開啟錄影資料夾");
    AppendMenuW(list,MF_STRING|(withCursor?MF_CHECKED:0)|(mode==Ready?0:MF_GRAYED),5,L"錄影包含滑鼠指標");
    AppendMenuW(list,MF_SEPARATOR,0,nullptr);
    HMENU audioMenu=CreatePopupMenu(),keys=CreatePopupMenu();
    for(int i=0;i<4;i++)AppendMenuW(audioMenu,MF_STRING|(soundMode==i?MF_CHECKED:0),100+i,audioNames[i]);
    for(int i=0;i<5;i++)AppendMenuW(keys,MF_STRING|(preferred==i?MF_CHECKED:0),200+i,choices[i].name);
    UINT flags=MF_POPUP|(mode==Ready?0:MF_GRAYED);
    AppendMenuW(list,flags,(UINT_PTR)audioMenu,(wstring(L"錄音  ·  ")+audioNames[soundMode]).c_str());
    AppendMenuW(list,flags,(UINT_PTR)keys,(L"快捷鍵  ·  "+key).c_str());
    AppendMenuW(list,MF_STRING,6,L"使用說明");
    AppendMenuW(list,MF_STRING,7,L"結束 QuickShot");
    POINT pt;GetCursorPos(&pt);SetForegroundWindow(wnd);
    int id=TrackPopupMenu(list,TPM_RETURNCMD|TPM_RIGHTBUTTON,pt.x,pt.y,0,wnd,nullptr);
    DestroyMenu(list);PostMessageW(wnd,WM_NULL,0,0);
    if(id==1)trigger();
    else if(id==2)pauseRec();
    else if(id==3 || id==4){
        try{ShellExecuteW(nullptr,L"open",folder(id==4).c_str(),nullptr,nullptr,SW_SHOW);}
        catch(...){warn(L"無法開啟資料夾。");}
    }else if(id==5)withCursor=!withCursor;
    else if((id>=100 && id<104)||(id>=200 && id<205)){
        if(applyPreference(id)){
            if(id>=200)notify(L"快捷鍵已設定",key);
            else notify(L"錄音來源已設定",audioNames[soundMode]);
        }else if(mode==Ready)warn(L"這組快捷鍵已被占用，仍使用 "+key);
    }
    else if(id==6)MessageBoxW(wnd,(L"QuickShot  1.1     免費 • 本機處理\n\n"+key+
        L"    框選範圍 / 停止錄影\nEnter    複製並儲存 PNG\nShift + Enter    只儲存 PNG\nR    錄製 MP4（系統匣可選錄音）\nCtrl + Z    復原標記\nAlt + P    暫停 / 繼續（若快捷鍵可用）\nEsc 或右鍵    取消框選\n\n拖動邊框調整大小，方向鍵微調位置。\nCtrl + A 選取游標所在螢幕。").c_str(),L"QuickShot",MB_OK|MB_TOPMOST);
    else if(id==7){quit=true;SendMessageW(wnd,WM_CLOSE,0,0);}
}
LRESULT CALLBACK procedure(HWND h,UINT msg,WPARAM wp,LPARAM lp){
    POINT pt={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
    if(msg==taskbar && taskbar){addIcon();return 0;}
    switch(msg){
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
    case WM_DISPLAYCHANGE:if(mode==Select)dismiss();else stop();return 0;
    case WM_TIMER:
        if(wp==2 && mode==Ready && binding!=preferred && bindKey(preferred))notify(L"QuickShot 快捷鍵已恢復",key);
        if(wp==1 && mode==Record)InvalidateRect(h,nullptr,FALSE);return 0;
    case Done:{
        rec.join();dismiss();
        if((HRESULT)wp==E_ABORT){notify(L"已取消錄影",L"尚未擷取畫面");}
        else if(FAILED((HRESULT)wp)){
            wchar_t error[250];swprintf_s(error,L"錄影失敗 (0x%08X)。請檢查錄音裝置或改用無聲，並確認 Windows 媒體功能、儲存空間與錄影範圍。",(unsigned)wp);
            wstring msgText=error,part=rec.result+L".part.mp4";
            if(rec.videoInputUnsupported)
                msgText=L"無法設定 MP4 影片輸入格式 (0x80004001)。目前的媒體元件未實作此功能。請使用具備 Media Foundation 的 Windows 10 或 11。";
            if(GetFileAttributesW(part.c_str())!=INVALID_FILE_ATTRIBUTES)
                msgText+=L"\n\n已保留部分檔案，可能無法播放。\n"+part;
            warn(msgText);
        }else{
            unsigned lost=rec.dropped.load();
            notify(lost?L"錄影已儲存，部分畫面未擷取":L"錄影已儲存",
                   lost?L"略過 "+std::to_wstring(lost)+L" 幀。\n"+rec.result:rec.result);
        }
        if(quit)DestroyWindow(h);return 0;}
    case WM_SETCURSOR:
        if(mode==Select){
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
            if(act==1)picture();else if(act==2)record();else if(act==3)dismiss();
            else if(act>=4)editTool(act-3);
            else if(penMode && PtInRect(&sel.r,pt)){
                marks.push_back({penMode,pt,pt});drawing=true;SetCapture(h);InvalidateRect(h,nullptr,FALSE);
            }
            else{if(sel.hit(pt,px(6))==Selection::New){marks.clear();penMode=0;}sel.begin(pt,px(6));SetCapture(h);InvalidateRect(h,nullptr,FALSE);}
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
        if(mode==Select && drawing){marks.back().b=pt;endPen();InvalidateRect(h,nullptr,FALSE);return 0;}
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
        else if(wp==VK_RETURN)picture(GetKeyState(VK_SHIFT)>=0);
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
        rec.join();if(binding>=0)UnregisterHotKey(h,10+binding);UnregisterHotKey(h,PauseId);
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
    setupKey();addIcon();
    if(binding!=preferred)notify(L"QuickShot 快捷鍵已變更",wstring(choices[preferred].name)+L" 已被占用，請用 "+key+L"。原快捷鍵可用時會自動切回。");
    else if(!wcsstr(args,L"/startup"))notify(L"QuickShot 已就緒",key+L" 框選，Enter 截圖，R 錄影。");
    MSG msg;
    while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}
    GdiplusShutdown(token);CoUninitialize();if(lock)CloseHandle(lock);return 0;
}

