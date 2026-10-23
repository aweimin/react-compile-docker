# 创建 Dockerfile

if docker inspect --type=image "${LINUX_DOCKER_NAME_TAG}" &>/dev/null; then
	docker rmi -f "${LINUX_DOCKER_NAME_TAG}"
fi

cat >Dockerfile <<EOF
FROM rockylinux/rockylinux:${LINUX_VERSION}

#php  https://blog.csdn.net/u010839420/article/details/135458939
#dnf module enable php:8.3

VOLUME [ "/var/log/" ]

RUN yum update -y && \\
    yum install -y \\
        openssl \\
        openssl-devel \\
        openssh-server \\
        net-tools \\
        java-1.8.0-openjdk \\
        git \\
        unzip \\
        dos2unix 
EOF


# 构建镜像
docker build -t "${LINUX_DOCKER_NAME_TAG}" .