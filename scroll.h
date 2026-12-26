// Manual scrolling. Require an unambiguous, exact overlap before appending.
Shot strip;
int viewport=0;
int overlapRows(const Surface& a,const Surface& b){
    if(a.w!=b.w || a.h<b.h)return 0;
    size_t stride=b.w*4;
    auto first=a.pixels+(a.h-b.h)*stride;
    if(!memcmp(first,b.pixels,b.h*stride))return 0;
    int match=0;
    for(int n=b.h-1;n>=std::max(16,b.h/5);--n){
        auto tail=first+(b.h-n)*stride;
        if(memcmp(tail,b.pixels,stride) || memcmp(tail+(n-1)*stride,b.pixels+(n-1)*stride,stride))continue;
        if(!memcmp(tail,b.pixels,n*stride)){
            if(match)return 0;
            match=n;
        }
    }
    return match;
}
void scrollStep(bool first){
    if(first && !marks.empty()){warn(ui::marksWarning());return;}
    try{
        if(first){
            if(height(sel.r)<32 || 1LL*width(sel.r)*height(sel.r)>32000000){warn(ui::areaLimit());return;}
            auto image=std::make_shared<Surface>();image->crop(desktop,sel.r);
            strip=image;viewport=image->h;remember();dismiss();
        }else{
            Surface next;next.init(strip->w,viewport);next.grab(lastArea,false);
            int n=overlapRows(*strip,next);
            int h=strip->h+viewport-n;
            if(!n || 1LL*strip->w*h>32000000 || h>32000)
                warn(tr(L"No unique overlap or size limit reached. This page was skipped.",L"無法對齊或超出尺寸上限，本頁未加入。",L"无法对齐或超出尺寸上限，本页未加入。"));
            else{
                auto combined=std::make_shared<Surface>();combined->init(strip->w,h);
                size_t stride=strip->w*4;
                memcpy(combined->pixels,strip->pixels,stride*strip->h);
                memcpy(combined->pixels+stride*strip->h,next.pixels+stride*n,stride*(viewport-n));
                strip=combined;
            }
        }
        int choice=MessageBoxW(wnd,(std::to_wstring(strip->w)+L" × "+std::to_wstring(strip->h)+L"\n"+
            tr(L"Continue? Yes — scroll down less than a page, then press the capture shortcut. No — copy now. Cancel — discard.",
            L"繼續長截圖？\n是　向下捲動，保留部分重疊後再按擷取快捷鍵。\n否　複製目前長圖。\n取消　捨棄長圖。",
            L"继续长截图？\n是　向下滚动，保留部分重叠后再按截图快捷键。\n否　复制当前长图。\n取消　丢弃长图。")+L"\n"+key).c_str(),
            L"QuickShot",MB_YESNOCANCEL|MB_TOPMOST);
        if(choice==IDNO){
            if(!strip->copy(wnd)){warn(ui::clipboardBusy());return;}
            pending=strip;notify(ui::copied(),ui::pasteHint());
        }
        if(choice!=IDYES)strip.reset();
    }catch(...){strip.reset();warn(ui::noDesktop());}
}
