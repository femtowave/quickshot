#define NOMINMAX
#include <windows.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Globalization.h>
#include <string>
#pragma comment(lib,"windowsapp.lib")

// Run on a worker. No network calls, temporary files or external OCR service.
std::wstring recognize(unsigned char* pixels,int w,int h,const wchar_t* language){
    using namespace winrt;
    using namespace Windows::Media::Ocr;
    using namespace Windows::Graphics::Imaging;
    using namespace Windows::Storage::Streams;
    init_apartment(apartment_type::multi_threaded);
    struct Cleanup { ~Cleanup(){winrt::uninit_apartment();} } cleanup;
    auto engine=OcrEngine::TryCreateFromLanguage(Windows::Globalization::Language(language));
    if(!engine)engine=OcrEngine::TryCreateFromUserProfileLanguages();
    if(!engine)throw std::runtime_error("OCR language unavailable");
    Buffer data(w*h*4);
    data.Length(data.Capacity());
    memcpy(data.data(),pixels,data.Length());
    auto bmp=SoftwareBitmap::CreateCopyFromBuffer(data,BitmapPixelFormat::Bgra8,w,h,BitmapAlphaMode::Ignore);
    auto result=engine.RecognizeAsync(bmp).get();
    std::wstring text;
    for(auto line:result.Lines()){
        if(!text.empty())text+=L"\r\n";
        text+=line.Text().c_str();
    }
    return text;
}
