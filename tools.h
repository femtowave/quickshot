void fitWindow(){
    POINT cursor;GetCursorPos(&cursor);
    RECT rect{};
    for(HWND h=GetTopWindow(nullptr);h;h=GetWindow(h,GW_HWNDNEXT)){
        if(h==wnd || !IsWindowVisible(h) || IsIconic(h))continue;
        DWORD hidden=0;
        DwmGetWindowAttribute(h,DWMWA_CLOAKED,&hidden,sizeof(hidden));
        if(hidden || (GetWindowLongW(h,GWL_EXSTYLE)&WS_EX_TRANSPARENT))continue;
        if(FAILED(DwmGetWindowAttribute(h,DWMWA_EXTENDED_FRAME_BOUNDS,&rect,sizeof(rect))))GetWindowRect(h,&rect);
        if(!PtInRect(&rect,cursor))continue;
        RECT clipped;
        if(IntersectRect(&clipped,&rect,&desk)){
            OffsetRect(&clipped,-desk.left,-desk.top);sel.r=clipped;return;
        }
    }
}
void chooseAudio(){
    HMENU m=CreatePopupMenu();
    for(int i=0;i<4;i++)AppendMenuW(m,MF_STRING|(soundMode==i?MF_CHECKED:0),100+i,audioName(i));
    POINT p;GetCursorPos(&p);
    int id=TrackPopupMenu(m,TPM_RETURNCMD,p.x,p.y,0,wnd,nullptr);
    DestroyMenu(m);
    if(id>=100 && id<=103)soundMode=id-100;
}
void moreTools(){
    HMENU m=CreatePopupMenu();
    auto add=[&](int id,const wchar_t* name,bool checked=false,bool enabled=true){
        AppendMenuW(m,MF_STRING|(checked?MF_CHECKED:0)|(enabled?0:MF_GRAYED),id,name);
    };
    add(1,tr(L"Clear marks\tDel",L"清除全部標記\tDel",L"清除全部标记\tDel"),false,!marks.empty());
    add(2,tr(L"Pixelate",L"馬賽克",L"马赛克"),penMode==7);
    add(3,tr(L"Blur",L"模糊",L"模糊"),penMode==8);
    add(4,tr(L"Color…",L"標記顏色…",L"标记颜色…"));
    for(int i:{2,4,6})add(10+i,(std::to_wstring(i)+L" px").c_str(),stroke==i);
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    add(5,tr(L"Exact size\tD",L"輸入尺寸\tD",L"输入尺寸\tD"));
    add(6,tr(L"Previous area\tF2",L"上次選區\tF2",L"上次选区\tF2"),false,!IsRectEmpty(&lastArea));
    add(7,tr(L"3 second countdown",L"錄影倒數 3 秒",L"录像倒数 3 秒"),delayed);
    add(8,tr(L"Highlight clicks",L"錄影顯示點擊",L"录像显示点击"),rec.clicks);
    add(9,tr(L"Save folder…",L"儲存資料夾…",L"保存文件夹…"));
    add(17,tr(L"Scroll capture\tL",L"捲動長截圖\tL",L"滚动长截图\tL"));
    POINT p;GetCursorPos(&p);
    int id=TrackPopupMenu(m,TPM_RETURNCMD,p.x,p.y,0,wnd,nullptr);DestroyMenu(m);
    switch(id){
    case 1:marks.clear();penMode=0;break;
    case 2:case 3:editTool(id+5);break;
    case 4:{
        static COLORREF custom[16]={};
        CHOOSECOLORW c={sizeof(c)};c.hwndOwner=wnd;c.lpCustColors=custom;
        c.rgbResult=tint;c.Flags=CC_RGBINIT|CC_FULLOPEN;
        if(ChooseColorW(&c))tint=c.rgbResult;
        break;}
    case 5:PostMessageW(wnd,WM_KEYDOWN,'D',0);break;
    case 6:recall();break;
    case 7:delayed=!delayed;break;
    case 8:rec.clicks=!rec.clicks;break;
    case 9:chooseCaptureDirectory();break;
    case 12:case 14:case 16:stroke=id-10;break;
    case 17:PostMessageW(wnd,WM_KEYDOWN,'L',0);break;
    }
}
void placeLabel(POINT p){
    wstring text;
    if(penMode==5){
        Input in{tr(L"Annotation",L"輸入標註文字",L"输入标注文字"),L""};
        if(!prompt(in))return;
        text=in.value;
    }else{
        int n=1;
        for(auto& a:marks)if(a.kind==6)++n;
        text=std::to_wstring(n);
    }
    marks.push_back({penMode,p,p,tint,stroke,text});
}
void exactSize(){
    Input in{tr(L"Width x height (px)",L"寬 x 高（像素）",L"宽 x 高（像素）"),
        std::to_wstring(width(sel.r))+L" x "+std::to_wstring(height(sel.r)),true};
    prompt(in);
}

