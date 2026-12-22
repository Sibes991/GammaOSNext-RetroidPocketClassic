// Android 14 headless smoke test. Each process loads exactly one driver.
#define VK_NO_PROTOTYPES
#include <hardware/hwvulkan.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <algorithm>
#include <chrono>
#include "vert.h"
#include "frag.h"

#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "failed line %d: %s\n", __LINE__, #x); exit(1); } } while (0)
#define CHECK(x) do { VkResult r_ = (x); if (r_ != VK_SUCCESS) { fprintf(stderr, "VkResult %d at %d\n", r_, __LINE__); exit(1); } } while (0)
#define GET(x) auto x = reinterpret_cast<PFN_##x>(lookup(instance, #x)); REQUIRE(x)

int main(int argc, char **argv) {
    setbuf(stdout, nullptr);
    REQUIRE(argc == 2);
    bool stock = strcmp(argv[1], "stock") == 0;
    bool layered = getenv("RPC_BLEND") != nullptr;
    bool tiles = getenv("RPC_TILES") != nullptr;
    REQUIRE(!(tiles && layered));
    void *lib = dlopen(stock ? "libvulkan.so" : argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    PFN_vkGetInstanceProcAddr lookup;
    hw_device_t *hal = nullptr;
    if (stock) {
        lookup = reinterpret_cast<PFN_vkGetInstanceProcAddr>(dlsym(lib, "vkGetInstanceProcAddr"));
    } else {
        auto module = static_cast<hw_module_t *>(dlsym(lib, "HMI"));
        REQUIRE(module && module->methods && !strcmp(module->id, "vulkan"));
        REQUIRE(module->methods->open(module, HWVULKAN_DEVICE_0, &hal) == 0 && hal);
        lookup = reinterpret_cast<hwvulkan_device_t *>(hal)->GetInstanceProcAddr;
    }
    REQUIRE(lookup);
    VkInstance instance = VK_NULL_HANDLE;
    GET(vkCreateInstance);
    VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.pApplicationName = "Classic offscreen check";
    app.apiVersion = VK_API_VERSION_1_2;
    VkInstanceCreateInfo ci{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ci.pApplicationInfo = &app;
    CHECK(vkCreateInstance(&ci, nullptr, &instance));
    GET(vkEnumeratePhysicalDevices); GET(vkGetPhysicalDeviceProperties2);
    GET(vkGetPhysicalDeviceMemoryProperties); GET(vkGetPhysicalDeviceQueueFamilyProperties);
    GET(vkCreateDevice); GET(vkDestroyInstance);
    VkPhysicalDevice gpu;
    uint32_t n = 1;
    CHECK(vkEnumeratePhysicalDevices(instance, &n, &gpu));
    REQUIRE(n == 1);
    VkPhysicalDeviceDriverProperties driver{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES};
    VkPhysicalDeviceProperties2 info{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, &driver};
    vkGetPhysicalDeviceProperties2(gpu, &info);
    auto &p = info.properties;
    printf("%s id=%08x %s %s sets=%u shared=%u\n", p.deviceName, p.deviceID, driver.driverName,
           driver.driverInfo, p.limits.maxBoundDescriptorSets, p.limits.maxComputeSharedMemorySize);
    REQUIRE((p.deviceID >> 8) == 0x060103);
    REQUIRE(stock ? driver.driverID == VK_DRIVER_ID_QUALCOMM_PROPRIETARY : driver.driverID == VK_DRIVER_ID_MESA_TURNIP);
    VkQueueFamilyProperties families[16];
    n = 16;
    vkGetPhysicalDeviceQueueFamilyProperties(gpu, &n, families);
    uint32_t family = 0;
    while (family < n && !(families[family].queueFlags & VK_QUEUE_GRAPHICS_BIT)) ++family;
    REQUIRE(family < n);
    float priority = 0.5f;
    VkDeviceQueueCreateInfo qi{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    qi.queueFamilyIndex = family; qi.queueCount = 1; qi.pQueuePriorities = &priority;
    VkDeviceCreateInfo di{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
    di.queueCreateInfoCount = 1; di.pQueueCreateInfos = &qi;
    VkDevice d;
    CHECK(vkCreateDevice(gpu, &di, nullptr, &d));
    GET(vkGetDeviceQueue); GET(vkCreateImage); GET(vkCreateBuffer);
    GET(vkAllocateMemory); GET(vkGetImageMemoryRequirements); GET(vkGetBufferMemoryRequirements);
    GET(vkBindImageMemory); GET(vkBindBufferMemory); GET(vkCreateImageView);
    GET(vkCreateRenderPass); GET(vkCreateFramebuffer); GET(vkCreateShaderModule);
    GET(vkCreateGraphicsPipelines); GET(vkCreatePipelineLayout); GET(vkCreateCommandPool);
    GET(vkAllocateCommandBuffers); GET(vkBeginCommandBuffer); GET(vkCmdBeginRenderPass);
    GET(vkCmdBindPipeline); GET(vkCmdDraw); GET(vkCmdEndRenderPass); GET(vkCmdPipelineBarrier);
    GET(vkCmdCopyImageToBuffer); GET(vkEndCommandBuffer); GET(vkQueueSubmit); GET(vkCreateFence);
    GET(vkWaitForFences); GET(vkMapMemory); GET(vkUnmapMemory); GET(vkDestroyDevice);
    GET(vkDestroyImage); GET(vkDestroyImageView); GET(vkDestroyBuffer); GET(vkFreeMemory);
    GET(vkDestroyRenderPass); GET(vkDestroyFramebuffer); GET(vkDestroyPipelineLayout);
    GET(vkDestroyPipeline); GET(vkDestroyShaderModule); GET(vkDestroyCommandPool); GET(vkDestroyFence);
    GET(vkResetCommandPool); GET(vkResetFences); GET(vkCmdSetScissor);
    VkQueue queue;
    vkGetDeviceQueue(d, family, 0, &queue);
    VkPhysicalDeviceMemoryProperties mem;
    vkGetPhysicalDeviceMemoryProperties(gpu, &mem);
    auto allocate = [&](VkMemoryRequirements req, VkMemoryPropertyFlags flags) {
        VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        ai.allocationSize = req.size;
        for (unsigned i = 0; i < mem.memoryTypeCount; i++) {
            if ((req.memoryTypeBits & (1u << i)) && (mem.memoryTypes[i].propertyFlags & flags) == flags) {
                ai.memoryTypeIndex = i;
                VkDeviceMemory m;
                CHECK(vkAllocateMemory(d, &ai, nullptr, &m));
                return m;
            }
        }
        exit(2);
    };
    constexpr uint32_t w = 640, h = 480;
    VkImageCreateInfo im{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
    im.imageType = VK_IMAGE_TYPE_2D; im.format = VK_FORMAT_R8G8B8A8_UNORM;
    im.extent = {w, h, 1}; im.mipLevels = im.arrayLayers = 1;
    im.samples = VK_SAMPLE_COUNT_1_BIT;
    im.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    VkImage image;
    CHECK(vkCreateImage(d, &im, nullptr, &image));
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(d, image, &req);
    auto imgMem = allocate(req, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    CHECK(vkBindImageMemory(d, image, imgMem, 0));
    VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    bi.size = w*h*4; bi.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT;
    VkBuffer buf;
    CHECK(vkCreateBuffer(d, &bi, nullptr, &buf));
    vkGetBufferMemoryRequirements(d, buf, &req);
    auto bufMem = allocate(req, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    CHECK(vkBindBufferMemory(d, buf, bufMem, 0));
    VkImageViewCreateInfo vi{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
    vi.image = image; vi.viewType = VK_IMAGE_VIEW_TYPE_2D; vi.format = im.format;
    vi.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    VkImageView view;
    CHECK(vkCreateImageView(d, &vi, nullptr, &view));
    VkAttachmentDescription att{};
    att.format = im.format; att.samples = im.samples;
    att.loadOp = (layered || tiles) ? VK_ATTACHMENT_LOAD_OP_CLEAR : VK_ATTACHMENT_LOAD_OP_DONT_CARE;
    att.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    att.finalLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    VkAttachmentReference ref{0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    VkSubpassDescription sub{};
    sub.colorAttachmentCount = 1; sub.pColorAttachments = &ref;
    VkSubpassDependency dep{0, VK_SUBPASS_EXTERNAL, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT, 0};
    VkRenderPassCreateInfo rp{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
    rp.attachmentCount = rp.subpassCount = rp.dependencyCount = 1;
    rp.pAttachments = &att; rp.pSubpasses = &sub; rp.pDependencies = &dep;
    VkRenderPass pass;
    CHECK(vkCreateRenderPass(d, &rp, nullptr, &pass));
    VkFramebufferCreateInfo fi{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
    fi.renderPass = pass; fi.attachmentCount = 1; fi.pAttachments = &view;
    fi.width = w; fi.height = h; fi.layers = 1;
    VkFramebuffer fb;
    CHECK(vkCreateFramebuffer(d, &fi, nullptr, &fb));
    VkPipelineLayoutCreateInfo li{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    VkPipelineLayout layout;
    CHECK(vkCreatePipelineLayout(d, &li, nullptr, &layout));
    VkPipelineShaderStageCreateInfo stages[2]{};
    for (int i=0; i<2; ++i) {
        VkShaderModuleCreateInfo sm{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        sm.pCode = i ? frag : vert; sm.codeSize = i ? sizeof(frag) : sizeof(vert);
        stages[i].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[i].pName = "main";
        stages[i].stage = i ? VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_VERTEX_BIT;
        CHECK(vkCreateShaderModule(d, &sm, nullptr, &stages[i].module));
    }
    VkPipelineVertexInputStateCreateInfo input{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    VkPipelineInputAssemblyStateCreateInfo assembly{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
    assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
    VkViewport viewport{0,0,w,h,0,1};
    VkRect2D rect{{0,0},{w,h}};
    VkPipelineViewportStateCreateInfo vp{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
    vp.viewportCount = vp.scissorCount = 1; vp.pViewports = &viewport; vp.pScissors = &rect;
    VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
    raster.lineWidth = 1;
    VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
    ms.rasterizationSamples = im.samples;
    VkPipelineColorBlendAttachmentState mask{};
    mask.colorWriteMask = 15;
    if (layered) {
        mask.blendEnable = VK_TRUE;
        mask.srcColorBlendFactor = VK_BLEND_FACTOR_ONE;
        mask.dstColorBlendFactor = VK_BLEND_FACTOR_ONE;
        mask.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
        mask.dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
    }
    VkPipelineColorBlendStateCreateInfo blend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
    blend.attachmentCount = 1; blend.pAttachments = &mask;
    VkGraphicsPipelineCreateInfo pi{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
    pi.stageCount = 2; pi.pStages = stages; pi.pVertexInputState = &input;
    pi.pInputAssemblyState = &assembly; pi.pViewportState = &vp; pi.pRasterizationState = &raster;
    pi.pMultisampleState = &ms; pi.pColorBlendState = &blend; pi.layout = layout; pi.renderPass = pass;
    VkDynamicState scissor = VK_DYNAMIC_STATE_SCISSOR;
    VkPipelineDynamicStateCreateInfo dynamic{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
    dynamic.dynamicStateCount = 1; dynamic.pDynamicStates = &scissor;
    if (tiles) pi.pDynamicState = &dynamic;
    VkPipeline pipeline;
    CHECK(vkCreateGraphicsPipelines(d, VK_NULL_HANDLE, 1, &pi, nullptr, &pipeline));
    VkCommandPoolCreateInfo poolInfo{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    poolInfo.queueFamilyIndex = family;
    VkCommandPool pool;
    CHECK(vkCreateCommandPool(d, &poolInfo, nullptr, &pool));
    VkCommandBufferAllocateInfo ca{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ca.commandPool = pool; ca.commandBufferCount = 1;
    VkCommandBuffer cmd;
    CHECK(vkAllocateCommandBuffers(d, &ca, &cmd));
    VkRenderPassBeginInfo start{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
    start.renderPass = pass; start.framebuffer = fb; start.renderArea = rect;
    VkClearValue clear{};
    if (layered || tiles) {
        start.clearValueCount = 1;
        start.pClearValues = &clear;
    }
    VkBufferImageCopy copy{};
    copy.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
    copy.imageExtent = im.extent;
    VkMemoryBarrier barrier{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
    barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT; barrier.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
    VkFenceCreateInfo fenceInfo{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    VkFence fence;
    CHECK(vkCreateFence(d, &fenceInfo, nullptr, &fence));
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.commandBufferCount = 1; si.pCommandBuffers = &cmd;
    using Clock = std::chrono::steady_clock;
    constexpr int samples = 160, warmup = 80;
    double times[samples];
    long sum = 0, low = 2000, high = 0;
    int reads = 0;
    // For small draws, time just command recording, rendering and the fence.
    // Use a separate untimed iteration to read back and verify that scene.
    for (int i=-warmup; i<samples + int(tiles); ++i) {
        auto t0 = Clock::now();
        CHECK(vkResetCommandPool(d, pool, 0));
        CHECK(vkResetFences(d, 1, &fence));
        VkCommandBufferBeginInfo cb{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        cb.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        CHECK(vkBeginCommandBuffer(cmd, &cb));
        vkCmdBeginRenderPass(cmd, &start, VK_SUBPASS_CONTENTS_INLINE);
        vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);
        if (tiles) {
            for (int y=0; y<int(h); y+=32) {
                for (int x=0; x<int(w); x+=32) {
                    VkRect2D tile{{x, y}, {32, 32}};
                    vkCmdSetScissor(cmd, 0, 1, &tile);
                    vkCmdDraw(cmd, 3, 1, 0, 0);
                }
            }
        } else {
            for (int draw=0; draw<12; ++draw) vkCmdDraw(cmd, 3, 1, 0, 0);
        }
        vkCmdEndRenderPass(cmd);
        if (!tiles || i == samples) {
            vkCmdCopyImageToBuffer(cmd, image, att.finalLayout, buf, 1, &copy);
            vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT,
                                 0, 1, &barrier, 0, nullptr, 0, nullptr);
        }
        CHECK(vkEndCommandBuffer(cmd));
        CHECK(vkQueueSubmit(queue, 1, &si, fence));
        CHECK(vkWaitForFences(d, 1, &fence, VK_TRUE, 5000000000ULL));
        if (i == samples) break;
        if (i >= 0) times[i] = std::chrono::duration<double, std::milli>(Clock::now()-t0).count();
        if (i >= 0 && i % 8 == 0) {
            FILE *f = fopen("/sys/class/kgsl/kgsl-3d0/gpuclk", "r");
            if (f) {
                long hz;
                if (fscanf(f, "%ld", &hz) == 1 && hz > 0) {
                    long mhz = hz / 1000000;
                    low = std::min(low, mhz);
                    high = std::max(high, mhz);
                    sum += mhz;
                    ++reads;
                }
                fclose(f);
            }
        }
    }
    std::sort(times, times+samples);
    printf("Scene: %s\n", tiles ? "small draws" : layered ? "additive" : "opaque");
    if (reads) printf("GPU MHz min/mean/max: %ld/%ld/%ld (%d samples)\n", low, sum/reads, high, reads);
    printf("640x480 %s, n=%d, median=%.3f ms, p95=%.3f ms\n",
           tiles ? "300 draws + wait" : "12 draws + copy + wait", samples,
           (times[79]+times[80])/2, times[151]);
    void *mapped;
    CHECK(vkMapMemory(d, bufMem, 0, bi.size, 0, &mapped));
    unsigned errors = 0;
    for (unsigned y=0; y<h; ++y) for (unsigned x=0; x<w; ++x) {
        auto px = static_cast<unsigned char *>(mapped) + 4*(y*w+x);
        errors += px[0] != (x&1)*255 || px[1] != (y&1)*255 ||
                  px[2] != ((x^y)&1)*255 || px[3] != 255;
    }
    printf("Pixels tested: %u, mismatches: %u\n", w*h, errors);
    vkUnmapMemory(d, bufMem);
    vkDestroyFence(d, fence, nullptr); vkDestroyCommandPool(d, pool, nullptr);
    vkDestroyPipeline(d, pipeline, nullptr); vkDestroyPipelineLayout(d, layout, nullptr);
    for (auto &s : stages) vkDestroyShaderModule(d, s.module, nullptr);
    vkDestroyFramebuffer(d, fb, nullptr); vkDestroyRenderPass(d, pass, nullptr);
    vkDestroyImageView(d, view, nullptr); vkDestroyImage(d, image, nullptr);
    vkDestroyBuffer(d, buf, nullptr); vkFreeMemory(d, imgMem, nullptr); vkFreeMemory(d, bufMem, nullptr);
    vkDestroyDevice(d, nullptr); vkDestroyInstance(instance, nullptr);
    if (hal) hal->close(hal);
    return errors ? 1 : 0;
}
