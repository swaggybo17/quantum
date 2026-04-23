# 前后端联调工作区

本目录用于同时运行以下两个项目：

- `quantum-mechanics/backend_agent`：FastAPI 后端
- `physics-llm-frontend`：Vue 3 + Vite 前端

## 目录结构

```text
前后端联调/
├─ quantum-mechanics/
│  └─ backend_agent/
└─ physics-llm-frontend/
```

## 首次安装

### 1. 根目录安装统一启动依赖

```powershell
cd E:\新建文件夹\前后端联调
npm install
```

### 2. 前端安装依赖

```powershell
cd E:\新建文件夹\前后端联调\physics-llm-frontend
npm install
```

### 3. 后端安装依赖

```powershell
cd E:\新建文件夹\前后端联调\quantum-mechanics\backend_agent
python -m pip install -r requirements.txt
```

## 后端环境变量

在 `E:\新建文件夹\前后端联调\quantum-mechanics\backend_agent` 下：

```powershell
Copy-Item .env.example .env
```

然后把 `.env` 里的 `MOONSHOT_API_KEY` 改成你的实际值。

## 一条命令启动前后端

```powershell
cd E:\新建文件夹\前后端联调
npm run dev
```

启动后：

- 前端地址：[http://127.0.0.1:5173](http://127.0.0.1:5173)
- 后端文档：[http://127.0.0.1:8000/docs](http://127.0.0.1:8000/docs)
- 健康检查：[http://127.0.0.1:8000/health](http://127.0.0.1:8000/health)

## 当前联调方式

- 前端请求路径统一使用 `/api/chat`
- Vite 会把 `/api` 代理到 `http://127.0.0.1:8000`
- 后端实际接口仍是 `POST /chat`

## 常见问题

- 如果前端打不开或依赖缺失，请先在 `physics-llm-frontend` 下重新执行 `npm install`
- 如果后端回答失败，请先检查 `quantum-mechanics/backend_agent/.env` 中的 `MOONSHOT_API_KEY`
- 如果根目录命令无法启动后端，请确认 `python` 已加入 PATH
- 如果浏览器能打开页面但无法对话，先确认后端窗口里 `uvicorn` 已成功启动
