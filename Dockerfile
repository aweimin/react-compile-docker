FROM rockylinux/rockylinux:9.7

#php  https://blog.csdn.net/u010839420/article/details/135458939
#dnf module enable php:8.3

VOLUME [ "/var/log/" ]

RUN yum update -y && \
    yum install -y \
        openssl \
        openssl-devel \
        openssh-server \
        net-tools \
        java-1.8.0-openjdk \
        git \
        unzip \
        dos2unix 
