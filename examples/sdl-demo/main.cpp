// A square you move with a pad, stick or arrow keys. Escape or Start quits.
// "--frames N" exits after N frames, for unattended tests.
#include <SDL.h>
#include <algorithm>
#include <cstdlib>
#include <iostream>
#include <string>

static int fail(const char *what)
{
    std::cerr << what << ": " << SDL_GetError() << "\n";
    SDL_Quit();
    return 1;
}

int main(int argc, char **argv)
{
    long limit = argc == 3 && std::string(argv[1]) == "--frames" ? std::atol(argv[2]) : -1;

    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER) != 0)
        return fail("SDL_Init");
    // malifb always gives a full-screen window; under Xfce this is a real size.
    SDL_Window *win = SDL_CreateWindow("Pandory SDL demo", SDL_WINDOWPOS_CENTERED,
                                       SDL_WINDOWPOS_CENTERED, 1280, 720, 0);
    if (!win)
        return fail("SDL_CreateWindow");
    SDL_Renderer *ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_PRESENTVSYNC);
    if (!ren)
        ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_SOFTWARE);
    if (!ren)
        return fail("SDL_CreateRenderer");

    SDL_RendererInfo info;
    SDL_GetRendererInfo(ren, &info);
    int w = 0, h = 0;
    SDL_GetRendererOutputSize(ren, &w, &h);
    std::cout << "video=" << SDL_GetCurrentVideoDriver() << " renderer=" << info.name
              << " size=" << w << "x" << h << std::endl;

    SDL_GameController *pad = nullptr;
    float x = w / 2.0f, y = h / 2.0f;
    const float size = 64, speed = 500;
    Uint32 last = SDL_GetTicks();
    bool running = true;

    for (long frame = 0; running && frame != limit; ++frame) {
        SDL_Event e;
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_QUIT || (e.type == SDL_KEYDOWN && e.key.keysym.sym == SDLK_ESCAPE) ||
                (e.type == SDL_CONTROLLERBUTTONDOWN && e.cbutton.button == SDL_CONTROLLER_BUTTON_START))
                running = false;
            else if (e.type == SDL_CONTROLLERDEVICEADDED && !pad)
                pad = SDL_GameControllerOpen(e.cdevice.which);
        }

        Uint32 now = SDL_GetTicks();
        float dt = std::min((now - last) / 1000.0f, 0.1f);
        last = now;

        const Uint8 *k = SDL_GetKeyboardState(nullptr);
        float dx = k[SDL_SCANCODE_RIGHT] - k[SDL_SCANCODE_LEFT];
        float dy = k[SDL_SCANCODE_DOWN] - k[SDL_SCANCODE_UP];
        if (pad) {
            auto button = [&](SDL_GameControllerButton b) { return SDL_GameControllerGetButton(pad, b); };
            dx += button(SDL_CONTROLLER_BUTTON_DPAD_RIGHT) - button(SDL_CONTROLLER_BUTTON_DPAD_LEFT);
            dy += button(SDL_CONTROLLER_BUTTON_DPAD_DOWN) - button(SDL_CONTROLLER_BUTTON_DPAD_UP);
            Sint16 ax = SDL_GameControllerGetAxis(pad, SDL_CONTROLLER_AXIS_LEFTX);
            Sint16 ay = SDL_GameControllerGetAxis(pad, SDL_CONTROLLER_AXIS_LEFTY);
            if (std::abs(ax) > 8000) dx += ax / 32767.0f;
            if (std::abs(ay) > 8000) dy += ay / 32767.0f;
        }
        x = std::clamp(x + std::clamp(dx, -1.0f, 1.0f) * speed * dt, size / 2, w - size / 2);
        y = std::clamp(y + std::clamp(dy, -1.0f, 1.0f) * speed * dt, size / 2, h - size / 2);

        SDL_SetRenderDrawColor(ren, 20, 24, 48, 255);
        SDL_RenderClear(ren);
        SDL_Rect r = {int(x - size / 2), int(y - size / 2), int(size), int(size)};
        SDL_SetRenderDrawColor(ren, 255, 136, 0, 255);
        SDL_RenderFillRect(ren, &r);
        SDL_RenderPresent(ren);
    }

    if (pad)
        SDL_GameControllerClose(pad);
    SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win);
    SDL_Quit();
    return 0;
}
